import XCTest
@testable import KinoPubDomain

final class HistoryDomainTests: XCTestCase {
  func testEntryKeepsProviderQualifiedIdentity() throws {
    let contentID = try XCTUnwrap(ContentID(provider: .anime365, integerValue: 42))
    let entry = HistoryEntry(
      contentID: contentID,
      kind: MediaKind(rawType: "serial"),
      localizedTitle: "Сериал",
      originalTitle: "Series",
      lastSeen: Date(timeIntervalSince1970: 100),
      episodeSubtitle: "S1 · E2",
      mediaID: 55)

    XCTAssertEqual(entry.id, contentID)
    XCTAssertTrue(entry.kind.isSeries)
    XCTAssertEqual(entry.episodeSubtitle, "S1 · E2")
  }

  func testUniqueIDDistinguishesEpisodesOfSameSeries() throws {
    let contentID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 7))
    let first = HistoryEntry(
      contentID: contentID,
      kind: MediaKind(rawType: "serial"),
      localizedTitle: "S",
      originalTitle: "S",
      lastSeen: Date(timeIntervalSince1970: 100),
      mediaID: 11)
    let second = HistoryEntry(
      contentID: contentID,
      kind: MediaKind(rawType: "serial"),
      localizedTitle: "S",
      originalTitle: "S",
      lastSeen: Date(timeIntervalSince1970: 100),
      mediaID: 12)

    XCTAssertNotEqual(first.uniqueID, second.uniqueID)
    XCTAssertEqual(Set([first.uniqueID, second.uniqueID]).count, 2)
  }

  func testPagePaginationMetadata() {
    let page = HistoryPage(entries: [], total: 3, current: 1, perPage: 1)
    XCTAssertTrue(page.hasMore)
    XCTAssertEqual(page.nextPage, 2)
  }
}
