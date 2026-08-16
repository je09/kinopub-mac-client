//
//  BookmarkPageCache.swift
//  KinoPubAppleClient
//
//  Last-known bookmark folder contents, persisted as one JSON file per folder. The screen shows
//  the cache instantly on open (no skeleton flicker when navigating back) and the network refresh
//  overwrites it in the background — the same cache-first pattern as the media detail page.
//

import Foundation
import KinoPubDomain

final class BookmarkPageCache: @unchecked Sendable {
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
    return base.appendingPathComponent("BookmarkPageCache", isDirectory: true)
  }

  func load(folder: LibraryFolder) -> [MediaSummary]? {
    guard let data = try? Data(contentsOf: fileURL(for: folder)) else { return nil }
    return try? JSONDecoder().decode([MediaSummary].self, from: data)
  }

  func save(folder: LibraryFolder, items: [MediaSummary]) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(items) else { return }
    try? data.write(to: fileURL(for: folder), options: .atomic)
  }

  private func fileURL(for folder: LibraryFolder) -> URL {
    directory.appendingPathComponent("bookmark-\(folder.id.rawValue).json")
  }
}
