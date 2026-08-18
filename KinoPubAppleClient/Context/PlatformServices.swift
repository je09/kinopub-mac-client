//
//  PlatformServices.swift
//  KinoPubAppleClient
//
//  Narrow adapters for process, AppKit, persistence, clock, filesystem, and playback capabilities.
//  Feature models receive these explicitly; previews use the in-memory/no-op implementations.
//

import AppKit
import Foundation
import MediaPlayer
import SwiftUI
import KinoPubBackend
import KinoPubKit
import KinoPubImagePipeline
import KinoPubUI

nonisolated protocol MediaExtrasProviding: Sendable {
  func facts(filmId: Int) async throws -> [MediaFact]
  func reviews(filmId: Int) async throws -> MediaReviewsSummary
  func staff(filmId: Int) async throws -> [CastCrewMember]
  func images(filmId: Int) async throws -> [MediaStill]
}

// The adapter owns the DTO boundary; consumers see only the neutral extra types.
struct EmptyMediaExtrasService: MediaExtrasProviding {
  func facts(filmId: Int) async throws -> [MediaFact] { [] }
  func reviews(filmId: Int) async throws -> MediaReviewsSummary { MediaReviewsSummary(items: []) }
  func staff(filmId: Int) async throws -> [CastCrewMember] { [] }
  func images(filmId: Int) async throws -> [MediaStill] { [] }
}

private struct AppNotificationCenterKey: EnvironmentKey {
  static let defaultValue = NotificationCenter()
}

extension EnvironmentValues {
  var appNotificationCenter: NotificationCenter {
    get { self[AppNotificationCenterKey.self] }
    set { self[AppNotificationCenterKey.self] = newValue }
  }
}

struct AppClock: Sendable {
  let now: @Sendable () -> Date

  static let continuous = AppClock(now: { Date() })
  static func fixed(_ date: Date) -> AppClock { AppClock(now: { date }) }
}

@MainActor
struct AuthorizationPlatformServices {
  let copyText: (String) -> Void
  let openURL: (URL) -> Void

  static let live = AuthorizationPlatformServices(
    copyText: { text in
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    },
    openURL: { NSWorkspace.shared.open($0) })

  static let disabled = AuthorizationPlatformServices(copyText: { _ in }, openURL: { _ in })
}

@MainActor
struct FileRevealAction: Sendable {
  let reveal: @MainActor @Sendable (URL) -> Void

  static let live = FileRevealAction { url in
    NSWorkspace.shared.activateFileViewerSelecting([url])
  }

  static let disabled = FileRevealAction { _ in }
}

struct ImagePipelineLoader: KinoImageLoading {
  let cache: ImageCache

  func cachedImage(for url: URL) -> KinoPlatformImage? {
    cache.cachedImage(for: url)
  }

  func image(for url: URL) async -> KinoPlatformImage? {
    await cache.image(for: url)
  }
}

nonisolated struct ImageCacheActions: Sendable {
  let diskUsageBytes: @Sendable () -> Int
  let clear: @Sendable () -> Void
  let purgeExpiredIfNeeded: @Sendable () -> Void

  static func live(cache: ImageCache) -> ImageCacheActions {
    ImageCacheActions(
      diskUsageBytes: { cache.diskUsageBytes() },
      clear: { cache.clear() },
      purgeExpiredIfNeeded: { cache.purgeExpiredIfNeeded() })
  }

  static let disabled = ImageCacheActions(
    diskUsageBytes: { 0 },
    clear: {},
    purgeExpiredIfNeeded: {})
}

@MainActor
struct WindowLevelActions {
  let apply: (Bool) -> Void

  static let live = WindowLevelActions { alwaysOnTop in
    NSApp.windows.forEach { $0.level = alwaysOnTop ? .floating : .normal }
  }
  static let disabled = WindowLevelActions(apply: { _ in })
}

@MainActor
struct ApplicationLifecycleActions {
  let restart: () -> Void

  /// Relaunches the app for settings that require a restart (e.g. language), then terminates.
  static let live = ApplicationLifecycleActions(restart: {
    if let executableURL = Bundle.main.executableURL {
      let process = Process()
      process.executableURL = executableURL
      process.arguments = Array(ProcessInfo.processInfo.arguments.dropFirst())
      try? process.run()
    }
    NSApp.terminate(nil)
  })
  static let disabled = ApplicationLifecycleActions(restart: {})
}

nonisolated protocol FileMetadataReading: Sendable {
  func fileExists(at url: URL) -> Bool
  func byteSize(of url: URL) -> Int64
  func appStorageRoots() -> [URL]
}

nonisolated struct SystemFileMetadataReader: FileMetadataReading {
  private let storageRoots: [URL]?

  init(storageRoots: [URL]? = nil) {
    self.storageRoots = storageRoots
  }

  func fileExists(at url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path)
  }

  func byteSize(of url: URL) -> Int64 {
    let fileManager = FileManager.default
    var isDirectory: ObjCBool = false
    guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }
    guard isDirectory.boolValue else {
      let attributes = try? fileManager.attributesOfItem(atPath: url.path)
      return (attributes?[.size] as? Int64) ?? 0
    }

    let keys: Set<URLResourceKey> = [
      .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey,
    ]
    guard
      let enumerator = fileManager.enumerator(
        at: url,
        includingPropertiesForKeys: Array(keys),
        options: [.skipsHiddenFiles]
      )
    else { return 0 }

    var total: Int64 = 0
    for case let child as URL in enumerator {
      let values = try? child.resourceValues(forKeys: keys)
      total += Int64(
        values?.totalFileAllocatedSize
          ?? values?.fileAllocatedSize
          ?? values?.fileSize
          ?? 0)
    }
    return total
  }

  func appStorageRoots() -> [URL] {
    if let storageRoots { return storageRoots }
    let home = URL(fileURLWithPath: NSHomeDirectory())
    return ["Documents", "Library", "tmp"].map { home.appendingPathComponent($0) }
  }
}

nonisolated struct InMemoryFileMetadataReader: FileMetadataReading {
  var sizes: [URL: Int64] = [:]
  var roots: [URL] = []

  func fileExists(at url: URL) -> Bool { sizes[url] != nil }
  func byteSize(of url: URL) -> Int64 { sizes[url] ?? 0 }
  func appStorageRoots() -> [URL] { roots }
}

@MainActor
protocol UserPreferences: AnyObject {
  var selectedLanguage: String { get }
  var streamQuality: StreamQuality { get }
  var threeDMode: ThreeDMode { get }
  var experimentalFeaturesEnabled: Bool { get }
  func setSelectedLanguage(_ language: String)
  func setStreamQuality(_ quality: StreamQuality)
  func setThreeDMode(_ mode: ThreeDMode)
  func setExperimentalFeaturesEnabled(_ enabled: Bool)
}

@MainActor
final class UserDefaultsPreferences: UserPreferences {
  private enum Key {
    static let selectedLanguage = "selectedLanguage"
    static let appleLanguages = "AppleLanguages"
    static let threeDMode = "preferredThreeDMode"
    static let experimentalFeaturesEnabled = "experimentalFeaturesEnabled"
  }

  private let defaults: UserDefaults

  init(defaults: UserDefaults) {
    self.defaults = defaults
  }

  var selectedLanguage: String {
    defaults.string(forKey: Key.selectedLanguage)
      ?? Locale.current.language.languageCode?.identifier
      ?? "en"
  }

  var streamQuality: StreamQuality {
    defaults.string(forKey: StreamQuality.userDefaultsKey)
      .flatMap(StreamQuality.init(rawValue:))
      ?? .auto
  }

  var threeDMode: ThreeDMode {
    defaults.string(forKey: Key.threeDMode)
      .flatMap(ThreeDMode.init(rawValue:))
      ?? .sbsMono
  }

  func setSelectedLanguage(_ language: String) {
    defaults.set(language, forKey: Key.selectedLanguage)
    defaults.set([language], forKey: Key.appleLanguages)
  }

  func setStreamQuality(_ quality: StreamQuality) {
    defaults.set(quality.rawValue, forKey: StreamQuality.userDefaultsKey)
  }

  func setThreeDMode(_ mode: ThreeDMode) {
    defaults.set(mode.rawValue, forKey: Key.threeDMode)
  }

  var experimentalFeaturesEnabled: Bool {
    defaults.bool(forKey: Key.experimentalFeaturesEnabled)
  }

  func setExperimentalFeaturesEnabled(_ enabled: Bool) {
    defaults.set(enabled, forKey: Key.experimentalFeaturesEnabled)
  }
}

@MainActor
final class InMemoryUserPreferences: UserPreferences {
  private(set) var selectedLanguage: String
  private(set) var streamQuality: StreamQuality
  private(set) var threeDMode: ThreeDMode
  private(set) var experimentalFeaturesEnabled: Bool

  init(
    selectedLanguage: String = "en",
    streamQuality: StreamQuality = .auto,
    threeDMode: ThreeDMode = .sbsMono,
    experimentalFeaturesEnabled: Bool = false
  ) {
    self.selectedLanguage = selectedLanguage
    self.streamQuality = streamQuality
    self.threeDMode = threeDMode
    self.experimentalFeaturesEnabled = experimentalFeaturesEnabled
  }

  func setSelectedLanguage(_ language: String) { selectedLanguage = language }
  func setStreamQuality(_ quality: StreamQuality) { streamQuality = quality }
  func setThreeDMode(_ mode: ThreeDMode) { threeDMode = mode }
  func setExperimentalFeaturesEnabled(_ enabled: Bool) { experimentalFeaturesEnabled = enabled }
}

@MainActor
protocol PlaybackActivityCoordinating: AnyObject {
  func beginExclusivePlayback()
  func endExclusivePlayback()
}

@MainActor
final class LivePlaybackActivityCoordinator: PlaybackActivityCoordinating {
  func beginExclusivePlayback() { PreviewPlaybackCoordinator.shared.beginExclusivePlayback() }
  func endExclusivePlayback() { PreviewPlaybackCoordinator.shared.endExclusivePlayback() }
}

@MainActor
final class NoopPlaybackActivityCoordinator: PlaybackActivityCoordinating {
  func beginExclusivePlayback() {}
  func endExclusivePlayback() {}
}

@MainActor
protocol PlayerRemoteCommandManaging: AnyObject {
  func configure(
    onPlay: @escaping @MainActor () -> Void,
    onPause: @escaping @MainActor () -> Void,
    onPrevious: @escaping @MainActor () -> Void,
    onNext: @escaping @MainActor () -> Void)
  func update(hasPrevious: Bool, hasNext: Bool)
  /// Publishes what Control Center / the Now Playing widget shows. Also makes the app the system's
  /// now-playing app, which is what routes the media keys to the commands above.
  func updateNowPlaying(
    title: String,
    subtitle: String?,
    duration: TimeInterval,
    elapsed: TimeInterval,
    isPlaying: Bool)
  func teardown()
}

@MainActor
final class SystemPlayerRemoteCommands: PlayerRemoteCommandManaging {
  private let commands: MPRemoteCommandCenter
  private let nowPlaying: MPNowPlayingInfoCenter
  private var targets: [(MPRemoteCommand, Any)] = []
  private var isPlaying = false

  init(commands: MPRemoteCommandCenter, nowPlaying: MPNowPlayingInfoCenter = .default()) {
    self.commands = commands
    self.nowPlaying = nowPlaying
  }

  func configure(
    onPlay: @escaping @MainActor () -> Void,
    onPause: @escaping @MainActor () -> Void,
    onPrevious: @escaping @MainActor () -> Void,
    onNext: @escaping @MainActor () -> Void
  ) {
    teardown()
    addTarget(commands.playCommand, enabled: true, action: onPlay)
    addTarget(commands.pauseCommand, enabled: true, action: onPause)
    // The keyboard play/pause key sends only this one; route it by the last published state.
    addTarget(commands.togglePlayPauseCommand, enabled: true) { [weak self] in
      self?.isPlaying == true ? onPause() : onPlay()
    }
    addTarget(commands.previousTrackCommand, enabled: false, action: onPrevious)
    addTarget(commands.nextTrackCommand, enabled: false, action: onNext)
  }

  func update(hasPrevious: Bool, hasNext: Bool) {
    commands.previousTrackCommand.isEnabled = hasPrevious
    commands.nextTrackCommand.isEnabled = hasNext
  }

  func updateNowPlaying(
    title: String,
    subtitle: String?,
    duration: TimeInterval,
    elapsed: TimeInterval,
    isPlaying: Bool
  ) {
    self.isPlaying = isPlaying
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: title,
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
      MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
    ]
    if let subtitle { info[MPMediaItemPropertyArtist] = subtitle }
    if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
    nowPlaying.nowPlayingInfo = info
    nowPlaying.playbackState = isPlaying ? .playing : .paused
  }

  func teardown() {
    for (command, target) in targets { command.removeTarget(target) }
    targets = []
    isPlaying = false
    commands.previousTrackCommand.isEnabled = false
    commands.nextTrackCommand.isEnabled = false
    commands.playCommand.isEnabled = false
    commands.pauseCommand.isEnabled = false
    commands.togglePlayPauseCommand.isEnabled = false
    nowPlaying.nowPlayingInfo = nil
    nowPlaying.playbackState = .stopped
  }

  private func addTarget(
    _ command: MPRemoteCommand,
    enabled: Bool,
    action: @escaping @MainActor () -> Void
  ) {
    command.isEnabled = enabled
    targets.append((command, command.addTarget { _ in
      Task { @MainActor in action() }
      return .success
    }))
  }
}

@MainActor
final class NoopPlayerRemoteCommands: PlayerRemoteCommandManaging {
  func configure(
    onPlay: @escaping @MainActor () -> Void,
    onPause: @escaping @MainActor () -> Void,
    onPrevious: @escaping @MainActor () -> Void,
    onNext: @escaping @MainActor () -> Void
  ) {}
  func update(hasPrevious: Bool, hasNext: Bool) {}
  func updateNowPlaying(
    title: String,
    subtitle: String?,
    duration: TimeInterval,
    elapsed: TimeInterval,
    isPlaying: Bool
  ) {}
  func teardown() {}
}

/// Rejects every URLSession request locally. Preview download managers use this protocol, making an
/// accidental remote URL a deterministic failure rather than a production request.
nonisolated final class PreviewBlockingURLProtocol: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
  }

  override func stopLoading() {}
}

/// No-op file adapter paired with the in-memory download database in previews.
struct InMemoryFileSaver: FileSaving {
  func saveFile(from sourceURL: URL, to destinationURL: URL) throws {}
  func removeFile(at sourceURL: URL) throws {}
  func getDocumentsDirectoryURL(forFilename filename: String) -> URL {
    URL(fileURLWithPath: "/in-memory").appendingPathComponent(filename)
  }
}
