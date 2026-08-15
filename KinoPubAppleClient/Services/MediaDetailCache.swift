//
//  MediaDetailCache.swift
//  KinoPubAppleClient
//
//  Last-known detail screen state, persisted as one JSON file per content id. The screen opens
//  from the cache instantly and refreshes from the network in the background (KISS: no
//  invalidation — the refresh always runs and overwrites).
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

final class MediaDetailCache: @unchecked Sendable {
  private let directory: URL

  init(directory: URL) {
    self.directory = directory
    try? FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true)
  }

  static func defaultDirectory() -> URL {
    let base = FileManager.default.urls(
      for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent("MediaDetailCache", isDirectory: true)
  }

  func load(contentID: ContentID) -> MediaDetailCacheEntry? {
    let url = fileURL(for: contentID)
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(MediaDetailCacheEntry.self, from: data)
  }

  func save(contentID: ContentID, entry: MediaDetailCacheEntry) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(entry) else { return }
    try? data.write(to: fileURL(for: contentID), options: .atomic)
  }

  private func fileURL(for contentID: ContentID) -> URL {
    // "anime365-36866.json" — the raw id is already provider-scoped.
    directory.appendingPathComponent(
      "\(contentID.provider.rawValue)-\(contentID.rawValue).json")
  }
}
