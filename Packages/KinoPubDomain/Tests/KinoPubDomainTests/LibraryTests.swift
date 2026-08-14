import XCTest
@testable import KinoPubDomain

final class LibraryDomainTests: XCTestCase {
  func testFolderNormalizesTitle() throws {
    let id = try XCTUnwrap(BookmarkFolderID(provider: .anime365, integerValue: 3))

    let folder = LibraryFolder(id: id, title: "  Favorites  ", itemCount: 4)

    XCTAssertEqual(folder?.title, "Favorites")
    XCTAssertEqual(folder?.itemCount, 4)
  }

  func testFolderRejectsInvalidValues() throws {
    let id = try XCTUnwrap(BookmarkFolderID(provider: .kinoPub, integerValue: 1))

    XCTAssertNil(LibraryFolder(id: id, title: " "))
    XCTAssertNil(LibraryFolder(id: id, title: "Folder", itemCount: -1))
  }

  func testItemStateKeepsProviderQualifiedFolders() throws {
    let contentID = try XCTUnwrap(ContentID(provider: .anime365, integerValue: 42))
    let folderID = try XCTUnwrap(BookmarkFolderID(provider: .anime365, integerValue: 7))

    let state = LibraryItemState(
      contentID: contentID,
      bookmarkFolderIDs: [folderID],
      inWatchlist: true,
      watched: false)

    XCTAssertEqual(state.bookmarkFolderIDs, [folderID])
    XCTAssertEqual(state.inWatchlist, true)
  }

  func testEpisodeMutationRetainsOpaqueProviderCoordinates() throws {
    let episodeID = try XCTUnwrap(EpisodeID(provider: .kinoPub, integerValue: 9))
    let locator = LibraryEpisodeLocator(
      id: episodeID,
      seasonNumber: 2,
      providerAssetID: "17")

    let mutation = LibraryMutation.episodeWatched(locator: locator, isWatched: true)

    XCTAssertEqual(
      mutation,
      .episodeWatched(locator: locator, isWatched: true))
  }
}
