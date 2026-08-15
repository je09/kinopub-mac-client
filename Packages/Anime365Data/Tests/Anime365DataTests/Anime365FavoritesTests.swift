import XCTest
import Foundation
import Anime365Backend
import KinoPubDomain
@testable import Anime365Data

final class Anime365FavoritesTests: XCTestCase {
  func testListsFavoritesAsSummaries() async throws {
    let client = ScriptedAnimeClient()
    client.seriesList = [Series(id: 42, myAnimeListId: 5114, year: 2006, titles: ["ru": "Нана"])]
    let repository = Anime365FavoritesRepository(client: client)
    let folder = BookmarkFolderID(provider: .anime365, integerValue: 1)!

    let items = try await repository.items(in: folder)

    XCTAssertEqual(items.map(\.id), [ContentID(provider: .anime365, integerValue: 42)])
    XCTAssertEqual(items.first?.title, "Нана")
    XCTAssertEqual(client.paths, ["/series/favorites"])
  }

  func testForeignFolderRejected() async {
    let repository = Anime365FavoritesRepository(client: ScriptedAnimeClient())
    do {
      _ = try await repository.items(in: BookmarkFolderID(provider: .kinoPub, integerValue: 1)!)
      XCTFail("expected rejection")
    } catch let MediaError.invalidContent(id) {
      XCTAssertEqual(id.provider, .kinoPub)
    } catch {
      XCTFail("unexpected \(error)")
    }
  }
}
