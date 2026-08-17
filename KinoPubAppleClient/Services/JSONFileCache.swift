//
//  JSONFileCache.swift
//  KinoPubAppleClient
//
//  Minimal persisted cache: one JSON file per key. Screens read it at construction (instant open,
//  no skeleton flicker) and the network refresh overwrites it in the background. The media detail
//  page and the bookmark folder shelves both ride this single implementation.
//

import Foundation

final class JSONFileCache<Value: Codable>: @unchecked Sendable {
  private let directory: URL

  init(directory: URL) {
    self.directory = directory
    try? FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true)
  }

  static func defaultDirectory(name: String) -> URL {
    let base = FileManager.default.urls(
      for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    return base.appendingPathComponent(name, isDirectory: true)
  }

  /// Synchronous read of one small entry (the cache-first instant paint); returns nil when absent.
  func load(forKey key: String) -> Value? {
    guard let data = try? Data(contentsOf: fileURL(forKey: key)) else { return nil }
    return try? JSONDecoder().decode(Value.self, from: data)
  }

  /// Entries are small (tens of KB) and writes are atomic; keeping them synchronous preserves
  /// read-your-writes across cache instances without coordination.
  func save(_ value: Value, forKey key: String) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(value) else { return }
    try? data.write(to: fileURL(forKey: key), options: .atomic)
  }

  /// Removes every cached file (logout/account switch).
  func clearAll() {
    for url in fileURLs() {
      try? FileManager.default.removeItem(at: url)
    }
  }

  /// Files currently in the cache directory (oldest first).
  func fileURLs() -> [URL] {
    let urls =
      (try? FileManager.default.contentsOfDirectory(
        at: directory, includingPropertiesForKeys: nil)) ?? []
    return urls
      .filter { $0.pathExtension == "json" }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
  }

  private func fileURL(forKey key: String) -> URL {
    // Keys can carry provider separators; sanitize so no key escapes the cache directory.
    let safeKey = key.map { character -> Character in
      character.isLetter || character.isNumber || character == "." || character == "-"
        ? character : "-"
    }
    return directory.appendingPathComponent("\(safeKey).json")
  }
}
