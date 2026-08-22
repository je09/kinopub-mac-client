import XCTest
import KinoPubDomain
@testable import KinoPub

@MainActor
final class MediaDetailCacheTests: XCTestCase {
  private lazy var directory: URL = {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("MediaDetailCacheTests-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }()

  private func makeEntry(cachedAt: Date = Date()) -> MediaDetailCacheEntry {
    var entry = MediaDetailCacheEntry()
    entry.cachedAt = cachedAt
    return entry
  }

  // Numeric ids collide across providers; the key must be provider-qualified.
  func testSameNumericIdAcrossProvidersDoesNotCollide() {
    let cache = MediaDetailCache(directory: directory)
    let kino = ContentID(provider: .kinoPub, rawValue: "123")!
    let anime = ContentID(provider: .anime365, rawValue: "123")!

    cache.save(contentID: kino, entry: makeEntry())
    cache.save(contentID: anime, entry: makeEntry())

    XCTAssertNotNil(cache.load(contentID: kino))
    XCTAssertNotNil(cache.load(contentID: anime))
  }

  // Entries older than the TTL are stale and must not be served.
  func testStaleEntryIsNotServed() {
    let cache = MediaDetailCache(directory: directory)
    let contentID = ContentID(provider: .kinoPub, rawValue: "7")!

    cache.save(
      contentID: contentID,
      entry: makeEntry(cachedAt: Date(timeIntervalSinceNow: -MediaDetailCache.entryTTL - 60)))

    XCTAssertNil(cache.load(contentID: contentID))
  }

  func testFreshEntrySurvivesReload() {
    let cache = MediaDetailCache(directory: directory)
    let contentID = ContentID(provider: .anime365, rawValue: "9")!
    cache.save(contentID: contentID, entry: makeEntry())

    let reloaded = MediaDetailCache(directory: directory)
    XCTAssertNotNil(reloaded.load(contentID: contentID))
  }

  // Logout clears the whole snapshot cache.
  func testClearAllRemovesEverySnapshot() {
    let cache = MediaDetailCache(directory: directory)
    cache.save(
      contentID: ContentID(provider: .kinoPub, rawValue: "1")!,
      entry: makeEntry())
    cache.save(
      contentID: ContentID(provider: .anime365, rawValue: "2")!,
      entry: makeEntry())

    cache.clearAll()

    XCTAssertTrue(cache.load(contentID: ContentID(provider: .kinoPub, rawValue: "1")!) == nil)
    XCTAssertTrue(cache.load(contentID: ContentID(provider: .anime365, rawValue: "2")!) == nil)
  }

  // Keys are sanitized into file names — a path separator in an id cannot escape the directory.
  func testKeyCannotEscapeTheCacheDirectory() {
    let cache = MediaDetailCache(directory: directory)
    let hostile = ContentID(provider: .kinoPub, rawValue: "../escape")!
    cache.save(contentID: hostile, entry: makeEntry())

    let escapePath = directory
      .deletingLastPathComponent()
      .appendingPathComponent("escape.json")
    XCTAssertFalse(FileManager.default.fileExists(atPath: escapePath.path))

    // The sanitized file lives inside the cache directory and loads back.
    XCTAssertNotNil(cache.load(contentID: hostile))
  }
}