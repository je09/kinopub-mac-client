import AppKit
import XCTest
@testable import KinoPubImagePipeline

final class ImageCacheTests: XCTestCase {
  func testConcurrentLoadsAreCoalesced() async {
    let loader = ImageLoaderStub(result: .success(response(status: 200)), delay: 50_000_000)
    let cache = makeCache(loader: loader)
    let url = URL(string: "https://images.test/poster")!

    async let first = cache.image(for: url)
    async let second = cache.image(for: url)
    let images = await [first, second]
    let callCount = await loader.callCount

    XCTAssertEqual(images.compactMap { $0 }.count, 2)
    XCTAssertEqual(callCount, 1)
  }

  func testCancellationDoesNotProduceAnImage() async {
    let loader = ImageLoaderStub(result: .success(response(status: 200)), delay: 1_000_000_000)
    let cache = makeCache(loader: loader)
    let task = Task { await cache.image(for: URL(string: "https://images.test/slow")!) }

    task.cancel()
    let image = await task.value

    XCTAssertNil(image)
  }

  func testExpiredDiskEntryIsRemoved() async throws {
    let store = InMemoryImageFileStore()
    let date = MutableDate(Date(timeIntervalSince1970: 100))
    let url = URL(string: "https://images.test/expired")!
    try store.write(imageData(), key: ImageCache.cacheKey(for: url), modifiedAt: date.value)
    date.value = Date(timeIntervalSince1970: 200)
    let cache = makeCache(
      loader: ImageLoaderStub(result: .failure(TestError.offline)),
      files: store,
      ttl: 10,
      now: { date.value })
    let image = await cache.image(for: url)

    XCTAssertNil(image)
    XCTAssertTrue(try store.entries().isEmpty)
  }

  func testCorruptDiskEntryIsRemoved() async throws {
    let store = InMemoryImageFileStore()
    let url = URL(string: "https://images.test/corrupt")!
    try store.write(Data("bad".utf8), key: ImageCache.cacheKey(for: url), modifiedAt: Date())
    let cache = makeCache(loader: ImageLoaderStub(result: .failure(TestError.offline)), files: store)
    let image = await cache.image(for: url)

    XCTAssertNil(image)
    XCTAssertTrue(try store.entries().isEmpty)
  }

  func testPermanentHTTPFailureIsNegativeCached() async {
    let loader = ImageLoaderStub(result: .success(response(status: 404)))
    let cache = makeCache(loader: loader)
    let url = URL(string: "https://images.test/missing")!
    let first = await cache.image(for: url)
    let second = await cache.image(for: url)
    let callCount = await loader.callCount

    XCTAssertNil(first)
    XCTAssertNil(second)
    XCTAssertEqual(callCount, 1)
  }

  func testTransportFailureIsNotNegativeCached() async {
    let loader = ImageLoaderStub(result: .failure(TestError.offline))
    let cache = makeCache(loader: loader)
    let url = URL(string: "https://images.test/offline")!
    let first = await cache.image(for: url)
    let second = await cache.image(for: url)
    let callCount = await loader.callCount

    XCTAssertNil(first)
    XCTAssertNil(second)
    XCTAssertEqual(callCount, 2)
  }

  func testMemoryWarningClearsOnlyMemoryTier() async {
    let loader = ImageLoaderStub(result: .success(response(status: 200)))
    let cache = makeCache(loader: loader)
    let url = URL(string: "https://images.test/poster")!
    let first = await cache.image(for: url)

    XCTAssertNotNil(first)
    XCTAssertNotNil(cache.cachedImage(for: url))
    cache.handleMemoryWarning()
    XCTAssertNil(cache.cachedImage(for: url))
    let second = await cache.image(for: url)
    let callCount = await loader.callCount
    XCTAssertNotNil(second)
    XCTAssertEqual(callCount, 1)
  }

  private func makeCache(
    loader: ImageLoaderStub,
    files: InMemoryImageFileStore = InMemoryImageFileStore(),
    ttl: TimeInterval = 1_000,
    now: @escaping @Sendable () -> Date = { Date() }
  ) -> ImageCache {
    ImageCache(
      ttl: ttl,
      loader: loader,
      files: files,
      maintenance: InMemoryMaintenanceStore(),
      now: now)
  }

  private func response(status: Int) -> (Data, URLResponse) {
    let url = URL(string: "https://images.test/image")!
    return (
      imageData(),
      HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
  }

  private func imageData() -> Data {
    let image = NSImage(size: NSSize(width: 1, height: 1))
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 1, height: 1).fill()
    image.unlockFocus()
    return image.tiffRepresentation!
  }
}

private actor ImageLoaderStub: ImageDataLoading {
  private let result: Result<(Data, URLResponse), Error>
  private let delay: UInt64
  private(set) var callCount = 0

  init(result: Result<(Data, URLResponse), Error>, delay: UInt64 = 0) {
    self.result = result
    self.delay = delay
  }

  func data(from url: URL) async throws -> (Data, URLResponse) {
    callCount += 1
    if delay > 0 { try await Task.sleep(nanoseconds: delay) }
    return try result.get()
  }
}

private final class InMemoryImageFileStore: ImageCacheFileStoring {
  private var values: [String: (Data, Date)] = [:]
  private let lock = NSLock()

  func read(key: String) throws -> (data: Data, modifiedAt: Date)? {
    lock.withLock { values[key].map { ($0.0, $0.1) } }
  }

  func write(_ data: Data, key: String, modifiedAt: Date) throws {
    lock.withLock { values[key] = (data, modifiedAt) }
  }

  func remove(key: String) throws {
    _ = lock.withLock { values.removeValue(forKey: key) }
  }

  func removeAll() throws {
    lock.withLock { values.removeAll() }
  }

  func entries() throws -> [ImageCacheFileEntry] {
    lock.withLock {
      values.map { ImageCacheFileEntry(key: $0.key, modifiedAt: $0.value.1, byteCount: $0.value.0.count) }
    }
  }
}

private final class InMemoryMaintenanceStore: ImageCacheMaintenanceStoring {
  private var date: Date?
  func lastMaintenanceDate() -> Date? { date }
  func setLastMaintenanceDate(_ date: Date) { self.date = date }
}

private final class MutableDate: @unchecked Sendable {
  var value: Date
  init(_ value: Date) { self.value = value }
}

private enum TestError: Error {
  case offline
}
