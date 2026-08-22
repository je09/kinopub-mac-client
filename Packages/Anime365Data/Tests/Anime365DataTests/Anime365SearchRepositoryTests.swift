import XCTest
import Foundation
import Anime365Backend
import KinoPubDomain
@testable import Anime365Data

final class Anime365SearchRepositoryTests: XCTestCase {
  func testTitleSearchMapsToCatalogQuery() async throws {
    let client = ScriptedAnimeClient()
    client.seriesList = (1...3).map { Series(id: $0, typeTitle: "Anime") }
    let repository = Anime365SearchRepository(catalog: Anime365CatalogAdapter(client: client))

    let page = try await repository.search(query: "nana", field: .title, page: 1)

    XCTAssertEqual(page.items.count, 3)
    XCTAssertEqual(page.current, 1)
    XCTAssertEqual(page.perPage, 50)
    XCTAssertEqual(client.paths, ["/series"])
  }

  func testPersonSearchReturnsEmpty() async throws {
    let client = ScriptedAnimeClient()
    let repository = Anime365SearchRepository(catalog: Anime365CatalogAdapter(client: client))

    let cast = try await repository.search(query: "Miyazaki", field: SearchField.cast, page: 1)
    let director = try await repository.search(query: "Kon", field: SearchField.director, page: 1)

    XCTAssertTrue(cast.items.isEmpty)
    XCTAssertTrue(director.items.isEmpty)
    XCTAssertTrue(client.paths.isEmpty)
  }
}
