//
//  LocalWatchProgressStore.swift
//  KinoPubAppleClient
//
//  Tracks watch progress locally so "Continue Watching" can surface a title the moment the
//  user has actually started it (> 10s), even before/without the backend recording it.
//

import Foundation
import KinoPubBackend
import KinoPubDomain

/// A locally persisted, provider-neutral resume point.
public struct LocalWatchEntry: Codable, Identifiable {
  public let record: PlaybackRecord
  public let season: Int?
  public let episode: Int?

  public var id: ContentID { record.contentID }
  public var position: Double { record.position }
  public var duration: Double { record.duration }
  public var updatedAt: Double { record.updatedAt.timeIntervalSince1970 }

  /// Watch classification for this resume point — the single source of truth (fraction / finished).
  public var watch: WatchProgress {
    WatchProgress(
      position: position,
      duration: duration,
      kind: season != nil || episode != nil ? .episode : .movie)
  }
  public var progress: Double? { watch.fraction }
  public var finished: Bool { watch.isFinished }

  init(record: PlaybackRecord, season: Int?, episode: Int?) {
    self.record = record
    self.season = season
    self.episode = episode
  }

  private enum CodingKeys: String, CodingKey {
    case item
    case contentID
    case episodeID
    case translationID
    case position
    case duration
    case season
    case episode
    case updatedAt
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let contentID: ContentID
    if let persistedID = try container.decodeIfPresent(ContentID.self, forKey: .contentID) {
      contentID = persistedID
    } else {
      let legacyItem = try container.decode(MediaItem.self, forKey: .item)
      guard let legacyID = ContentID(provider: .kinoPub, integerValue: legacyItem.id) else {
        throw DecodingError.dataCorruptedError(
          forKey: .contentID,
          in: container,
          debugDescription: "Legacy media identifier must be positive."
        )
      }
      contentID = legacyID
    }

    let episodeID = try container.decodeIfPresent(EpisodeID.self, forKey: .episodeID)
    let translationID = try container.decodeIfPresent(TranslationID.self, forKey: .translationID)
    let position = try container.decode(Double.self, forKey: .position)
    let duration = try container.decode(Double.self, forKey: .duration)
    let updatedAt = try container.decode(Double.self, forKey: .updatedAt)
    guard let record = PlaybackRecord(
      contentID: contentID,
      episodeID: episodeID,
      translationID: translationID,
      position: position,
      duration: duration,
      updatedAt: Date(timeIntervalSince1970: updatedAt)
    ) else {
      throw DecodingError.dataCorruptedError(
        forKey: .position,
        in: container,
        debugDescription: "Local watch entry contains invalid playback progress."
      )
    }

    self.record = record
    season = try container.decodeIfPresent(Int.self, forKey: .season)
    episode = try container.decodeIfPresent(Int.self, forKey: .episode)
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(record.contentID, forKey: .contentID)
    try container.encodeIfPresent(record.episodeID, forKey: .episodeID)
    try container.encodeIfPresent(record.translationID, forKey: .translationID)
    try container.encode(record.position, forKey: .position)
    try container.encode(record.duration, forKey: .duration)
    try container.encodeIfPresent(season, forKey: .season)
    try container.encodeIfPresent(episode, forKey: .episode)
    try container.encode(record.updatedAt.timeIntervalSince1970, forKey: .updatedAt)
  }
}

/// Thread-safe, file-backed store of local resume points.
final class LocalWatchProgressStore {

  /// Minimum playback before an item is considered "started" and worth resuming — the shared
  /// `WatchProgress` floor, so the local store and the classifier never disagree.
  static let minimumSeconds: Double = WatchProgress.startedSeconds

  private let fileURL: URL?
  private let now: () -> Date
  private let lock = NSLock()
  /// Content opened this session; prevents recording unrelated player callbacks.
  private var knownContentIDs: Set<ContentID> = []
  private var entries: [ContentID: LocalWatchEntry] = [:]

  init(fileURL: URL, now: @escaping () -> Date = Date.init) {
    self.fileURL = fileURL
    self.now = now
    load()
  }

  /// Side-effect-free store for previews and feature tests.
  init(inMemoryWith now: @escaping () -> Date = Date.init) {
    self.fileURL = nil
    self.now = now
  }

  /// Transitional DTO boundary used by detail screens.
  func cacheItem(_ item: MediaItem) {
    guard let contentID = item.contentID else { return }
    register(contentID)
  }

  func register(_ contentID: ContentID) {
    lock.lock(); defer { lock.unlock() }
    knownContentIDs.insert(contentID)
  }

  /// Record a provider-neutral resume point after a display snapshot has been cached.
  func recordProgress(_ record: PlaybackRecord, season: Int?, episode: Int?) {
    guard record.position >= Self.minimumSeconds, record.position < record.duration else { return }
    lock.lock(); defer { lock.unlock() }
    guard knownContentIDs.contains(record.contentID) || entries[record.contentID] != nil else { return }
    entries[record.contentID] = LocalWatchEntry(
      record: record,
      season: season,
      episode: episode)
    persist()
  }

  /// Records a completed title (position == duration) so it stays in the local history for
  /// providers without a server-side history (Anime365). The entry is a history item, never a
  /// resume point — `entry(for:)` rejects it.
  func recordFinished(contentID: ContentID, season: Int?, episode: Int?, duration: Double) {
    guard duration.isFinite, duration > 0,
          let record = PlaybackRecord(
            contentID: contentID,
            position: duration,
            duration: duration,
            updatedAt: now())
    else { return }
    lock.lock(); defer { lock.unlock() }
    entries[contentID] = LocalWatchEntry(record: record, season: season, episode: episode)
    persist()
  }

  /// Provider-aware progress write; the preferred path for all providers.
  func recordProgress(
    contentID: ContentID,
    position: Double,
    duration: Double,
    season: Int?,
    episode: Int?
  ) {
    guard let record = PlaybackRecord(
      contentID: contentID,
      position: position,
      duration: duration,
      updatedAt: now())
    else { return }
    recordProgress(record, season: season, episode: episode)
  }

  /// Transitional kino.pub boundary for legacy callers that still expose numeric transport IDs.
  func recordProgress(mediaId: Int, position: Double, duration: Double, season: Int?, episode: Int?) {
    guard let contentID = ContentID(provider: .kinoPub, integerValue: mediaId),
          let record = PlaybackRecord(
            contentID: contentID,
            position: position,
            duration: duration,
            updatedAt: now())
    else { return }
    recordProgress(record, season: season, episode: episode)
  }

  /// The resume entry for an item, if any (and past the minimum threshold). A completed entry
  /// (position == duration) is history, not a resume point.
  /// A movie (`season == nil`) matches by id alone — there's a single resume point per movie.
  func entry(for contentID: ContentID, season: Int?, episode: Int?) -> LocalWatchEntry? {
    lock.lock(); defer { lock.unlock() }
    guard let entry = entries[contentID],
          entry.position >= Self.minimumSeconds,
          entry.position < entry.duration
    else { return nil }
    if season == nil {
      return entry.season == nil ? entry : nil
    }
    return (entry.season == season && entry.episode == episode) ? entry : nil
  }

  /// Transitional kino.pub boundary for detail screens that still expose numeric transport IDs.
  func entry(forId id: Int, season: Int?, episode: Int?) -> LocalWatchEntry? {
    guard let contentID = ContentID(provider: .kinoPub, integerValue: id) else { return nil }
    return entry(for: contentID, season: season, episode: episode)
  }

  /// Most-recently-watched first.
  func allEntries() -> [LocalWatchEntry] {
    lock.lock(); defer { lock.unlock() }
    return entries.values
      .filter { $0.position >= Self.minimumSeconds }
      .sorted { $0.updatedAt > $1.updatedAt }
  }

  func clear(_ contentID: ContentID) {
    lock.lock(); defer { lock.unlock() }
    entries[contentID] = nil
    persist()
  }

  /// Transitional kino.pub boundary.
  func clear(id: Int) {
    guard let contentID = ContentID(provider: .kinoPub, integerValue: id) else { return }
    clear(contentID)
  }

  /// Removes every resume point for one provider (kino.pub logout must not wipe Anime365 marks).
  func clear(provider: ProviderID) {
    lock.lock(); defer { lock.unlock() }
    let affected = entries.keys.filter { $0.provider == provider }
    guard !affected.isEmpty else { return }
    for key in affected { entries[key] = nil }
    persist()
  }

  // MARK: - Persistence

  private func load() {
    guard let fileURL,
          let data = try? Data(contentsOf: fileURL),
          let decoded = try? JSONDecoder().decode([LocalWatchEntry].self, from: data)
    else { return }
    entries = Dictionary(decoded.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
  }

  /// Must be called with `lock` held.
  private func persist() {
    guard let fileURL,
          let data = try? JSONEncoder().encode(Array(entries.values))
    else { return }
    try? data.write(to: fileURL, options: .atomic)
  }
}
