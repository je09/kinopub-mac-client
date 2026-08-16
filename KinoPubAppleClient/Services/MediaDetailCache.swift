//
//  MediaDetailCache.swift
//  KinoPubAppleClient
//
//  Last-known detail screen state (one JSON file per content id) — a thin typed view over the
//  shared JSONFileCache. The screen opens from the cache instantly and refreshes in the background.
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
  private let cache: JSONFileCache<MediaDetailCacheEntry>

  init(directory: URL) {
    self.cache = JSONFileCache(directory: directory)
  }

  static func defaultDirectory() -> URL {
    JSONFileCache<MediaDetailCacheEntry>.defaultDirectory(name: "MediaDetailCache")
  }

  func load(contentID: ContentID) -> MediaDetailCacheEntry? {
    cache.load(forKey: contentID.rawValue)
  }

  func save(contentID: ContentID, entry: MediaDetailCacheEntry) {
    cache.save(entry, forKey: contentID.rawValue)
  }
}
