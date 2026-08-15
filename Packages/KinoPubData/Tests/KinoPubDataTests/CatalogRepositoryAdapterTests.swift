import XCTest
import KinoPubBackend
import KinoPubDomain
@testable import KinoPubData

final class CatalogRepositoryAdapterTests: XCTestCase {
  func testFilterQueryBuildsRequestAndMapsPage() async throws {
    let client = ScriptedCatalogClient()
    let adapter = CatalogRepositoryAdapter(client: client)

    let page = try await adapter.mediaSummaries(query: MediaQuery(
      kind: .serial,
      genre: "7",
      year: "2024",
      sort: "created-"), forceRefresh: false)

    XCTAssertEqual(page.items.map(\.title), ["Item 1", "Item 2"])
    XCTAssertEqual(
      page.items.map(\.id),
      [1, 2].map { ContentID(provider: .kinoPub, integerValue: $0) })
    XCTAssertEqual(page.offset, 0)
    XCTAssertEqual(page.total, 2)
    XCTAssertTrue(page.hasMore)
    XCTAssertEqual(client.lastFilterQuery, "genre=7&sort=created-&type=serial&year=2024")
  }

  func testSearchQueryRoutesToSearchEndpoint() async throws {
    let client = ScriptedCatalogClient()
    let adapter = CatalogRepositoryAdapter(client: client)

    let page = try await adapter.mediaSummaries(query: MediaQuery(query: "matrix"), forceRefresh: false)

    XCTAssertEqual(page.items.map(\.title), ["Item 1", "Item 2"])
    XCTAssertTrue(client.paths.contains("/v1/items/search"))
  }

  func testPaginationOffsetMapsToPageNumber() async throws {
    let client = ScriptedCatalogClient()
    let adapter = CatalogRepositoryAdapter(client: client)

    let page = try await adapter.mediaSummaries(query: MediaQuery(offset: 50), forceRefresh: false)

    XCTAssertEqual(page.offset, 50)
    XCTAssertEqual(client.lastFilterPage, 2)
    XCTAssertEqual(client.lastFilterQuery, "page=2")
  }

  func testClientSideFacetsTrimResults() async throws {
    let client = ScriptedCatalogClient(items: [
      .fixture(id: 1, title: "Item 1", quality: 1080, ac3: 1),
      .fixture(id: 2, title: "Item 2", quality: 720, ac3: 0),
      .fixture(id: 3, title: "4K AC3", quality: 2160, ac3: 1)
    ])
    let adapter = CatalogRepositoryAdapter(client: client)

    // Three items: only the 4K + AC3 one satisfies the quality/ac3 facets.
    let page = try await adapter.mediaSummaries(query: MediaQuery(
      kind: .movie,
      qualityMin: 2160,
      requiresAC3: true), forceRefresh: false)

    XCTAssertEqual(page.items.map(\.title), ["4K AC3"])
    // The transport drops the best-effort quality/conditions params (server ignores them).
    XCTAssertEqual(client.lastFilterQuery, "type=movie")
  }

  func testForeignContentIDRejected() async {
    let client = ScriptedCatalogClient()
    let adapter = CatalogRepositoryAdapter(client: client)
    let foreign = ContentID(provider: .anime365, rawValue: "1")!

    do {
      _ = try await adapter.mediaDetails(contentID: foreign)
      XCTFail("expected foreign id rejection")
    } catch let MediaError.invalidContent(id) {
      XCTAssertEqual(id, foreign)
    } catch {
      XCTFail("unexpected error \(error)")
    }
  }
}

/// Scripted client returning deterministic responses and recording filter request details.
private final class ScriptedCatalogClient: HTTPClient, @unchecked Sendable {
  private(set) var paths: [String] = []
  private(set) var lastFilterQuery = ""
  private(set) var lastFilterPage: Int?
  private let items: [MediaItem]

  init(items: [MediaItem] = [
    .fixture(id: 1, title: "Item 1", quality: 1080, ac3: 1),
    .fixture(id: 2, title: "Item 2", quality: 720, ac3: 0)
  ]) {
    self.items = items
  }

  private var page: PaginatedData<MediaItem> {
    PaginatedData(
      items: items,
      pagination: Pagination(total: items.count, current: 1, perpage: 50))
  }

  func performRequest<U: Decodable>(
    with requestData: Endpoint,
    decodingType: U.Type,
    forceRefresh: Bool
  ) async throws -> U {
    paths.append(requestData.path)
    if let filter = requestData as? FilterItemsRequest {
      lastFilterQuery = Self.queryString(filter.parameters)
      lastFilterPage = filter.parameters?["page"].map { Int(String(describing: $0)) ?? 0 }
    }
    switch requestData.path {
    case "/v1/items", "/v1/items/search":
      return page as! U
    default:
      throw APIClientError.invalidRequest("unexpected path \(requestData.path)")
    }
  }

  func clearCache() {}

  private static func queryString(_ parameters: HTTPParameters?) -> String {
    guard let parameters else { return "" }
    return parameters.keys.sorted()
      .map { "\($0)=\(String(describing: parameters[$0]!))" }
      .joined(separator: "&")
  }
}

private extension MediaItem {
  /// Rebuild via JSON (MediaItem has no public mutator).
  static func fixture(id: Int, title: String, quality: Int, ac3: Int) -> MediaItem {
    let json = """
    {
      "id": \(id), "type": "movie", "subtype": "movie", "title": "\(title)",
      "year": 2024, "cast": "A", "director": "B", "genres": [], "countries": [],
      "voice": null, "duration": {"average": 0, "total": 100}, "langs": 0,
      "quality": \(quality), "plot": "Plot", "imdb": 0, "imdb_rating": 8.1,
      "imdb_votes": 0, "kinopoisk": null, "kinopoisk_rating": 8.3,
      "kinopoisk_votes": 0, "rating": 0, "rating_votes": 0, "rating_percentage": 0,
      "views": 1, "comments": 0,
      "posters": {"small": "", "medium": "https://cdn.example/m.jpg", "big": "", "wide": ""},
      "trailer": null, "finished": true, "advert": false, "poor_quality": false,
      "created_at": null, "updated_at": null, "in_watchlist": false, "subscribed": null,
      "ac3": \(ac3), "bookmarks": null, "seasons": null, "videos": null, "skeleton": false
    }
    """.data(using: .utf8)!
    return try! JSONDecoder().decode(MediaItem.self, from: json)
  }
}
