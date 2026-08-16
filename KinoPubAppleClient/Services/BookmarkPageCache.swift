//
//  BookmarkPageCache.swift
//  KinoPubAppleClient
//
//  Last-known bookmark folder contents (one JSON file per folder) — a thin typed view over the
//  shared JSONFileCache. The screen shows the cache instantly on open (no skeleton flicker when
//  navigating back) and the network refresh overwrites it in the background.
//

import Foundation
import KinoPubDomain

final class BookmarkPageCache {
  private let cache: JSONFileCache<[MediaSummary]>

  init(directory: URL) {
    self.cache = JSONFileCache(directory: directory)
  }

  static func defaultDirectory() -> URL {
    JSONFileCache<[MediaSummary]>.defaultDirectory(name: "BookmarkPageCache")
  }

  func load(folder: LibraryFolder) -> [MediaSummary]? {
    cache.load(forKey: folder.id.rawValue)
  }

  func save(folder: LibraryFolder, items: [MediaSummary]) {
    cache.save(items, forKey: folder.id.rawValue)
  }
}
