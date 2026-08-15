//
//  IMDbIDCache.swift
//  KinoPubAppleClient
//
//  Persists the IMDb id resolved for Anime365 titles (the Anime365 API carries imdbId=0), so the
//  romaji search runs once per title instead of on every details visit. Also caches the aggregate
//  rating so search cards do not re-fetch it.
//

import Foundation
import KinoPubDomain

/// Persisted cache of resolved IMDb ids and ratings, keyed by the provider-qualified content id.
nonisolated protocol IMDbIDCaching: Sendable {
  func cachedID(for contentID: ContentID) async -> String?
  func store(_ imdbID: String, for contentID: ContentID) async
  func cachedRating(for contentID: ContentID) async -> Double?
  func store(rating: Double, for contentID: ContentID) async
}

actor IMDbIDCache: IMDbIDCaching {
  private let defaults: UserDefaults
  private let idPrefix = "imdbID."
  private let ratingPrefix = "imdbRating."

  init(defaults: UserDefaults) {
    self.defaults = defaults
  }

  private static func key(_ prefix: String, for contentID: ContentID) -> String {
    prefix + contentID.description
  }

  func cachedID(for contentID: ContentID) -> String? {
    defaults.string(forKey: Self.key(idPrefix, for: contentID))
  }

  func store(_ imdbID: String, for contentID: ContentID) {
    defaults.set(imdbID, forKey: Self.key(idPrefix, for: contentID))
  }

  func cachedRating(for contentID: ContentID) -> Double? {
    defaults.object(forKey: Self.key(ratingPrefix, for: contentID)) as? Double
  }

  func store(rating: Double, for contentID: ContentID) {
    defaults.set(rating, forKey: Self.key(ratingPrefix, for: contentID))
  }
}
