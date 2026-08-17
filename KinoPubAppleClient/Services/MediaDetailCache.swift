//
//  MediaDetailCache.swift
//  KinoPubAppleClient
//
//  Last-known detail screen state (one JSON file per content id) — a thin typed view over the
//  shared JSONFileCache. The screen opens from the cache instantly and refreshes in the background.
//  Keys are provider-qualified (kino.pub-123 vs anime365-123) and entries are purged past a TTL.
//

import Foundation
import KinoPubDomain

/// Everything the detail screen publishes, flattened for JSON (dictionary keys are strings).
struct MediaDetailCacheEntry: Codable {
  var details: MediaDetails?
  var franchiseSeasons: [FranchiseSeason] = []
  var franchiseDetails: [Int: MediaDetails] = [:]
  var imdbID: String?
  var episodeMetadata: [Int: IMDbEpisodeInfo] = [:]
  var imdbCastNames: [String] = []
  var imdbDirectorNames: [String] = []
  var imdbTrailerURL: URL?
  var imdbTrailerThumbnailURL: URL?
  /// "season-episode" → IMDb rating (JSON-safe dict key).
  var episodeRatings: [String: Double] = [:]
  var cachedAt: Date = Date()
}

final class MediaDetailCache {
  /// Entries older than this are stale.
  static let entryTTL: TimeInterval = 30 * 24 * 60 * 60

  private let cache: JSONFileCache<MediaDetailCacheEntry>

  init(directory: URL) {
    self.cache = JSONFileCache(directory: directory)
    purgeStaleEntries()
  }

  static func defaultDirectory() -> URL {
    JSONFileCache<MediaDetailCacheEntry>.defaultDirectory(name: "MediaDetailCache")
  }

  func load(contentID: ContentID) -> MediaDetailCacheEntry? {
    guard let entry = cache.load(forKey: Self.key(for: contentID)),
          Date().timeIntervalSince(entry.cachedAt) <= Self.entryTTL
    else { return nil }
    return entry
  }

  func save(contentID: ContentID, entry: MediaDetailCacheEntry) {
    cache.save(entry, forKey: Self.key(for: contentID))
  }

  /// Removes every cached snapshot (account switch / logout).
  func clearAll() {
    cache.clearAll()
  }

  /// Provider-qualified cache key: numeric ids collide across providers, so the provider is part
  /// of the key (e.g. `kino.pub-123` vs `anime365-123`).
  private static func key(for contentID: ContentID) -> String {
    "\(contentID.provider.rawValue)-\(contentID.rawValue)"
  }

  /// Bounds directory growth by dropping snapshots past the TTL. Uses the file modification date
  /// (atomic writes keep it aligned with the entry's `cachedAt`) so purging never decodes every
  /// cached entry.
  private func purgeStaleEntries() {
    let now = Date()
    for url in cache.fileURLs() {
      let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
      guard let modified = values?.contentModificationDate,
            now.timeIntervalSince(modified) > Self.entryTTL
      else { continue }
      try? FileManager.default.removeItem(at: url)
    }
  }
}