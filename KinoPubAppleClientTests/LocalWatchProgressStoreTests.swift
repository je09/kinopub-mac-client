import XCTest
import KinoPubBackend
import KinoPubDomain
@testable import KinoPub

@MainActor
final class LocalWatchProgressStoreTests: XCTestCase {
  private lazy var directory: URL = {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("LocalWatchProgressStoreTests-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }()
  private lazy var fileURL: URL = directory.appendingPathComponent("progress.json")
  
  func testBelowMinimumAndUnknownItemsAreNotRecorded() {
    let store = LocalWatchProgressStore(fileURL: fileURL)
    
    store.recordProgress(mediaId: 1, position: 20, duration: 100, season: nil, episode: nil)
    store.cacheItem(.mock(id: 2))
    store.recordProgress(
      mediaId: 2,
      position: LocalWatchProgressStore.minimumSeconds - 1,
      duration: 100,
      season: nil,
      episode: nil
    )
    
    XCTAssertTrue(store.allEntries().isEmpty)
  }
  
  func testLatestProgressReplacesSameMediaAndPreservesEpisodeIdentity() {
    var timestamp: TimeInterval = 100
    let store = LocalWatchProgressStore(
      fileURL: fileURL,
      now: { Date(timeIntervalSince1970: timestamp) }
    )
    store.cacheItem(.mock(id: 42))
    
    store.recordProgress(mediaId: 42, position: 30, duration: 100, season: 1, episode: 2)
    timestamp = 200
    store.recordProgress(mediaId: 42, position: 50, duration: 100, season: 1, episode: 3)
    
    XCTAssertNil(store.entry(forId: 42, season: 1, episode: 2))
    let latest = store.entry(forId: 42, season: 1, episode: 3)
    XCTAssertEqual(latest?.position, 50)
    XCTAssertEqual(latest?.updatedAt, 200)
    XCTAssertEqual(store.allEntries().map(\.id.integerValue), [42])
  }
  
  func testEntriesPersistAcrossStoreInstancesAndClearPersists() {
    let first = LocalWatchProgressStore(fileURL: fileURL)
    first.cacheItem(.mock(id: 7))
    first.recordProgress(mediaId: 7, position: 25, duration: 100, season: nil, episode: nil)
    
    let reloaded = LocalWatchProgressStore(fileURL: fileURL)
    XCTAssertEqual(reloaded.entry(forId: 7, season: nil, episode: nil)?.position, 25)
    
    reloaded.clear(id: 7)
    XCTAssertTrue(LocalWatchProgressStore(fileURL: fileURL).allEntries().isEmpty)
  }
  
  func testLegacyEntriesMigrateToKinoPubIdentity() throws {
    let legacy = LegacyLocalWatchEntry(
      item: .mock(id: 8),
      position: 25,
      duration: 100,
      season: nil,
      episode: nil,
      updatedAt: 200)
    try JSONEncoder().encode([legacy]).write(to: fileURL)

    let entry = LocalWatchProgressStore(fileURL: fileURL).allEntries().first

    XCTAssertEqual(entry?.id.provider, .kinoPub)
    XCTAssertEqual(entry?.id.integerValue, 8)
  }

  func testProviderQualifiedEntriesDoNotCollide() throws {
    let store = LocalWatchProgressStore(fileURL: fileURL)
    let kinoPubID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 12))
    let anime365ID = try XCTUnwrap(ContentID(provider: .anime365, integerValue: 12))
    store.register(kinoPubID)
    store.register(anime365ID)
    let date = Date(timeIntervalSince1970: 100)
    let kinoPubRecord = try XCTUnwrap(PlaybackRecord(
      contentID: kinoPubID, position: 20, duration: 100, updatedAt: date))
    let anime365Record = try XCTUnwrap(PlaybackRecord(
      contentID: anime365ID, position: 30, duration: 100, updatedAt: date))

    store.recordProgress(kinoPubRecord, season: nil, episode: nil)
    store.recordProgress(anime365Record, season: nil, episode: nil)

    XCTAssertEqual(store.entry(for: kinoPubID, season: nil, episode: nil)?.position, 20)
    XCTAssertEqual(store.entry(for: anime365ID, season: nil, episode: nil)?.position, 30)
    XCTAssertEqual(store.allEntries().count, 2)
  }

  func testCorruptPersistenceStartsEmpty() throws {
    try Data("not-json".utf8).write(to: fileURL)
    
    let store = LocalWatchProgressStore(fileURL: fileURL)
    
    XCTAssertTrue(store.allEntries().isEmpty)
  }

  // Finished Anime365 titles have no server history: the local entry must stay as history,
  // but never surface as a resume point.
  func testFinishedEntryIsHistoryButNotResume() {
    let store = LocalWatchProgressStore(fileURL: fileURL)
    let contentID = ContentID(provider: .anime365, rawValue: "42")!
    store.register(contentID)

    store.recordFinished(contentID: contentID, season: 1, episode: 3, duration: 1500)

    // History: the completed title is still listed.
    XCTAssertEqual(store.allEntries().count, 1)
    XCTAssertEqual(store.allEntries().first?.position, 1500)
    // Resume: a completed entry is not a continue point.
    XCTAssertNil(store.entry(for: contentID, season: 1, episode: 3))
    // Clearing from history forgets it.
    store.clear(contentID)
    XCTAssertTrue(store.allEntries().isEmpty)
  }

  // The provider-aware read path must not route through the legacy numeric overload.
  func testEntriesAreKeyedByProviderNotNumericId() {
    let store = LocalWatchProgressStore(fileURL: fileURL)
    let kino = ContentID(provider: .kinoPub, rawValue: "42")!
    let anime = ContentID(provider: .anime365, rawValue: "42")!
    store.register(kino)
    store.register(anime)

    store.recordProgress(contentID: kino, position: 30, duration: 100, season: 1, episode: 2)
    store.recordProgress(contentID: anime, position: 80, duration: 100, season: 1, episode: 2)

    // Same numeric id, different providers: each resolves its own resume point.
    XCTAssertEqual(store.entry(for: kino, season: 1, episode: 2)?.position, 30)
    XCTAssertEqual(store.entry(for: anime, season: 1, episode: 2)?.position, 80)
  }

  // Clearing one provider must never wipe another provider's marks.
  func testClearProviderKeepsOtherProviders() {
    let store = LocalWatchProgressStore(fileURL: fileURL)
    let kino = ContentID(provider: .kinoPub, rawValue: "1")!
    let anime = ContentID(provider: .anime365, rawValue: "1")!
    store.register(kino)
    store.register(anime)
    store.recordProgress(contentID: kino, position: 40, duration: 100, season: nil, episode: nil)
    store.recordProgress(contentID: anime, position: 50, duration: 100, season: nil, episode: nil)

    store.clear(provider: .kinoPub)

    XCTAssertNil(store.entry(for: kino, season: nil, episode: nil))
    XCTAssertEqual(store.entry(for: anime, season: nil, episode: nil)?.position, 50)
  }
}

private struct LegacyLocalWatchEntry: Codable {
  let item: MediaItem
  let position: Double
  let duration: Double
  let season: Int?
  let episode: Int?
  let updatedAt: Double
}
