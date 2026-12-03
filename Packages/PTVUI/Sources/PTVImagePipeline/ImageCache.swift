import CryptoKit
import Foundation
#if canImport(AppKit)
import AppKit
public typealias PlatformImage = NSImage
#else
import UIKit
public typealias PlatformImage = UIImage
#endif

public protocol ImageDataLoading: Sendable {
  func data(from url: URL) async throws -> (Data, URLResponse)
}

public struct URLSessionImageDataLoader: ImageDataLoading {
  private let session: URLSession

  public init(session: URLSession) {
    self.session = session
  }

  public func data(from url: URL) async throws -> (Data, URLResponse) {
    try await session.data(from: url)
  }
}

public protocol ImageCacheFileStoring {
  func read(key: String) throws -> (data: Data, modifiedAt: Date)?
  func write(_ data: Data, key: String, modifiedAt: Date) throws
  func remove(key: String) throws
  func removeAll() throws
  func entries() throws -> [ImageCacheFileEntry]
}

public struct ImageCacheFileEntry: Equatable, Sendable {
  public let key: String
  public let modifiedAt: Date
  public let byteCount: Int

  public init(key: String, modifiedAt: Date, byteCount: Int) {
    self.key = key
    self.modifiedAt = modifiedAt
    self.byteCount = byteCount
  }
}

public protocol ImageCacheMaintenanceStoring {
  func lastMaintenanceDate() -> Date?
  func setLastMaintenanceDate(_ date: Date)
}

public final class ImageCache: @unchecked Sendable {
  public static let shared = ImageCache(
    ttl: 60 * 60 * 24 * 182,
    loader: URLSessionImageDataLoader(session: .shared),
    files: FileSystemImageCacheStore.default(),
    maintenance: UserDefaultsImageCacheMaintenanceStore(defaults: .standard))

  private let memory = NSCache<NSString, PlatformImage>()
  private let negativeResponses = NSCache<NSString, NSDate>()
  private let loader: any ImageDataLoading
  private let files: any ImageCacheFileStoring
  private let maintenance: any ImageCacheMaintenanceStoring
  private let now: @Sendable () -> Date
  private let ttl: TimeInterval
  private let negativeTTL: TimeInterval
  private let maxDiskBytes: Int
  private let requests = ImageRequestRegistry()
  private let ioQueue = DispatchQueue(label: "com.ptv.imagecache.io", qos: .utility)
  private lazy var memoryPressureSource: DispatchSourceMemoryPressure = {
    let source = DispatchSource.makeMemoryPressureSource(eventMask: .warning, queue: .main)
    source.setEventHandler { [weak self] in self?.handleMemoryWarning() }
    source.resume()
    return source
  }()

  public init(
    ttl: TimeInterval,
    maxDiskBytes: Int = 512 * 1024 * 1024,
    negativeTTL: TimeInterval = 86_400,
    loader: any ImageDataLoading,
    files: any ImageCacheFileStoring,
    maintenance: any ImageCacheMaintenanceStoring,
    now: @escaping @Sendable () -> Date = { Date() }
  ) {
    self.ttl = ttl
    self.maxDiskBytes = maxDiskBytes
    self.negativeTTL = negativeTTL
    self.loader = loader
    self.files = files
    self.maintenance = maintenance
    self.now = now
    memory.countLimit = 300
    _ = memoryPressureSource
  }

  public func cachedImage(for url: URL) -> PlatformImage? {
    memory.object(forKey: Self.cacheKey(for: url) as NSString)
  }

  public func image(for url: URL) async -> PlatformImage? {
    let cacheKey = Self.cacheKey(for: url)
    let nsKey = cacheKey as NSString
    if let image = memory.object(forKey: nsKey) { return image }
    if let expiry = negativeResponses.object(forKey: nsKey) {
      if expiry.timeIntervalSince(now()) > 0 { return nil }
      negativeResponses.removeObject(forKey: nsKey)
    }

    guard let data = await requests.value(for: cacheKey, operation: { [weak self] in
      guard let self else { return nil }
      return await self.loadData(for: url, cacheKey: cacheKey)
    }), !Task.isCancelled, let image = PlatformImage(data: data) else { return nil }
    memory.setObject(image, forKey: nsKey)
    return image
  }

  public func clear() {
    memory.removeAllObjects()
    negativeResponses.removeAllObjects()
    ioQueue.sync { try? files.removeAll() }
  }

  public func handleMemoryWarning() {
    memory.removeAllObjects()
  }

  public func purgeExpiredIfNeeded(minimumInterval: TimeInterval = 7 * 24 * 60 * 60) {
    let date = now()
    guard date.timeIntervalSince(maintenance.lastMaintenanceDate() ?? .distantPast) >= minimumInterval else {
      return
    }
    maintenance.setLastMaintenanceDate(date)
    purgeExpired()
  }

  public func purgeExpired() {
    ioQueue.async { [self] in
      guard let entries = try? files.entries() else { return }
      let date = now()
      var fresh: [ImageCacheFileEntry] = []
      for entry in entries {
        if date.timeIntervalSince(entry.modifiedAt) >= ttl {
          try? files.remove(key: entry.key)
        } else {
          fresh.append(entry)
        }
      }
      var total = fresh.reduce(0) { $0 + $1.byteCount }
      for entry in fresh.sorted(by: { $0.modifiedAt < $1.modifiedAt }) where total > maxDiskBytes {
        try? files.remove(key: entry.key)
        total -= entry.byteCount
      }
    }
  }

  public func diskUsageBytes() -> Int {
    ioQueue.sync { (try? files.entries().reduce(0) { $0 + $1.byteCount }) ?? 0 }
  }

  public func formattedDiskUsage() -> String {
    ByteCountFormatter.string(fromByteCount: Int64(diskUsageBytes()), countStyle: .file)
  }

  private func loadData(for url: URL, cacheKey: String) async -> Data? {
    if let cached = ioQueue.sync(execute: { readFreshData(key: cacheKey) }) {
      return cached
    }

    guard !Task.isCancelled else { return nil }
    let outcome: ImageLoadOutcome
    do {
      let (data, response) = try await loader.data(from: url)
      guard !Task.isCancelled else { return nil }
      if let response = response as? HTTPURLResponse, !(200..<300).contains(response.statusCode) {
        outcome = .httpFailure(response.statusCode)
      } else if PlatformImage(data: data) != nil {
        outcome = .loaded(data)
      } else {
        outcome = .corruptData
      }
    } catch is CancellationError {
      return nil
    } catch {
      outcome = .transportFailure
    }

    switch outcome {
    case let .loaded(data):
      ioQueue.sync { try? files.write(data, key: cacheKey, modifiedAt: now()) }
      return data
    case let .httpFailure(status) where [403, 404, 410].contains(status):
      let expiry = NSDate(timeIntervalSince1970: now().timeIntervalSince1970 + negativeTTL)
      negativeResponses.setObject(expiry, forKey: cacheKey as NSString)
      return nil
    case .httpFailure, .corruptData, .transportFailure:
      return nil
    }
  }

  private func readFreshData(key: String) -> Data? {
    guard let entry = try? files.read(key: key) else { return nil }
    guard now().timeIntervalSince(entry.modifiedAt) < ttl else {
      try? files.remove(key: key)
      return nil
    }
    guard PlatformImage(data: entry.data) != nil else {
      try? files.remove(key: key)
      return nil
    }
    return entry.data
  }

  static func cacheKey(for url: URL) -> String {
    SHA256.hash(data: Data(url.absoluteString.utf8))
      .map { String(format: "%02x", $0) }
      .joined()
  }
}

private enum ImageLoadOutcome {
  case loaded(Data)
  case httpFailure(Int)
  case corruptData
  case transportFailure
}

private actor ImageRequestRegistry {
  private struct Waiter {
    let id: UUID
    let continuation: CheckedContinuation<Data?, Never>
  }

  private var waiters: [String: [Waiter]] = [:]
  private var running: Set<String> = []
  private var pendingRegistrations: Set<UUID> = []
  private var cancelledWaiters: Set<UUID> = []

  func value(
    for key: String,
    operation: @escaping @Sendable () async -> Data?
  ) async -> Data? {
    let id = UUID()
    pendingRegistrations.insert(id)
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        register(id: id, key: key, operation: operation, continuation: continuation)
      }
    } onCancel: {
      Task { await self.cancel(id: id, key: key) }
    }
  }

  private func register(
    id: UUID,
    key: String,
    operation: @escaping @Sendable () async -> Data?,
    continuation: CheckedContinuation<Data?, Never>
  ) {
    pendingRegistrations.remove(id)
    guard cancelledWaiters.remove(id) == nil else {
      continuation.resume(returning: nil)
      return
    }
    waiters[key, default: []].append(Waiter(id: id, continuation: continuation))
    guard running.insert(key).inserted else { return }
    Task.detached { [weak self] in
      let value = await operation()
      await self?.complete(key: key, value: value)
    }
  }

  private func cancel(id: UUID, key: String) {
    guard let index = waiters[key]?.firstIndex(where: { $0.id == id }) else {
      if pendingRegistrations.contains(id) { cancelledWaiters.insert(id) }
      return
    }
    let waiter = waiters[key]?.remove(at: index)
    if waiters[key]?.isEmpty == true { waiters[key] = nil }
    waiter?.continuation.resume(returning: nil)
  }

  private func complete(key: String, value: Data?) {
    running.remove(key)
    let completed = waiters.removeValue(forKey: key) ?? []
    completed.forEach { $0.continuation.resume(returning: value) }
  }
}

public struct FileSystemImageCacheStore: ImageCacheFileStoring {
  private let directory: URL
  private let fileManager: FileManager

  public init(directory: URL, fileManager: FileManager) {
    self.directory = directory
    self.fileManager = fileManager
    try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  public static func `default`() -> FileSystemImageCacheStore {
    let manager = FileManager.default
    let caches = (try? manager.url(
      for: .cachesDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true)) ?? manager.temporaryDirectory
    return FileSystemImageCacheStore(
      directory: caches.appendingPathComponent("PTVImageCache", isDirectory: true),
      fileManager: manager)
  }

  public func read(key: String) throws -> (data: Data, modifiedAt: Date)? {
    let url = directory.appendingPathComponent(key)
    guard fileManager.fileExists(atPath: url.path) else { return nil }
    let attributes = try fileManager.attributesOfItem(atPath: url.path)
    let date = attributes[.modificationDate] as? Date ?? .distantPast
    return (try Data(contentsOf: url), date)
  }

  public func write(_ data: Data, key: String, modifiedAt: Date) throws {
    let url = directory.appendingPathComponent(key)
    try data.write(to: url, options: .atomic)
    try fileManager.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: url.path)
  }

  public func remove(key: String) throws {
    let url = directory.appendingPathComponent(key)
    if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
  }

  public func removeAll() throws {
    for entry in try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
      try fileManager.removeItem(at: entry)
    }
  }

  public func entries() throws -> [ImageCacheFileEntry] {
    try fileManager.contentsOfDirectory(
      at: directory,
      includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])
      .compactMap { url in
        let values = try url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        guard let date = values.contentModificationDate else { return nil }
        return ImageCacheFileEntry(
          key: url.lastPathComponent,
          modifiedAt: date,
          byteCount: values.fileSize ?? 0)
      }
  }
}

public struct UserDefaultsImageCacheMaintenanceStore: ImageCacheMaintenanceStoring {
  private let defaults: UserDefaults
  private let key: String

  public init(
    defaults: UserDefaults,
    key: String = "PTVImageCacheLastMaintenance"
  ) {
    self.defaults = defaults
    self.key = key
  }

  public func lastMaintenanceDate() -> Date? {
    defaults.object(forKey: key) as? Date
  }

  public func setLastMaintenanceDate(_ date: Date) {
    defaults.set(date, forKey: key)
  }
}
