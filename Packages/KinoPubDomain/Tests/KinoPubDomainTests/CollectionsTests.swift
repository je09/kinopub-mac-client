import XCTest
@testable import KinoPubDomain

final class CollectionsTests: XCTestCase {
  func testCollectionNormalizesTitleAndRetainsMetadata() throws {
    let updatedAt = Date(timeIntervalSince1970: 100)
    let collection = try XCTUnwrap(
      CuratedCollection(
        id: 7,
        title: "  Editors' picks  ",
        watchersCount: 12,
        viewsCount: 34,
        itemsCount: 5,
        updatedAt: updatedAt
      ))

    XCTAssertEqual(collection.title, "Editors' picks")
    XCTAssertEqual(collection.watchersCount, 12)
    XCTAssertEqual(collection.viewsCount, 34)
    XCTAssertEqual(collection.itemsCount, 5)
    XCTAssertEqual(collection.updatedAt, updatedAt)
  }

  func testCollectionRejectsProviderInvalidIdentityAndTitle() {
    XCTAssertNil(CuratedCollection(id: 0, title: "Valid"))
    XCTAssertNil(CuratedCollection(id: 1, title: "  "))
  }
}
