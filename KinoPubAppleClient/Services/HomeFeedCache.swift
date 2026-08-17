//
//  HomeFeedCache.swift
//  KinoPubAppleClient
//
//  Last-known Home feed (one JSON file) — a thin typed view over the shared JSONFileCache. The
//  screen opens from the cache instantly (no skeleton flash) and the background refresh overwrites
//  it. The feed is a single snapshot: shelves + hero, replaced wholesale on every successful fetch.
//

import Foundation
import KinoPubDomain

final class HomeFeedCache {
  private static let cacheKey = "home"

  private let cache: JSONFileCache<HomeFeed>

  init(directory: URL) {
    self.cache = JSONFileCache(directory: directory)
  }

  static func defaultDirectory() -> URL {
    JSONFileCache<HomeFeed>.defaultDirectory(name: "HomeFeedCache")
  }

  func load() -> HomeFeed? {
    cache.load(forKey: Self.cacheKey)
  }

  func save(_ feed: HomeFeed) {
    cache.save(feed, forKey: Self.cacheKey)
  }

  /// Removes the snapshot (logout / account switch).
  func clearAll() {
    cache.clearAll()
  }
}