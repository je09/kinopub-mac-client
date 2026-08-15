import XCTest
import KinoPubBackend
import KinoPubDomain
@testable import KinoPubData

final class HomeFeedRepositoryAdapterTests: XCTestCase {
  func testBuildsShelvesAndHeroFromFeeds() async throws {
    let client = ScriptedHomeClient()
    let adapter = HomeFeedRepositoryAdapter(client: client)

    let feed = try await adapter.home(forceRefresh: false)

    XCTAssertEqual(feed.shelves.map(\.title), ["New Movies", "New Series"])
    XCTAssertEqual(feed.shelves.flatMap(\.items).count, 4)
    XCTAssertFalse(feed.hero.isEmpty)
    XCTAssertTrue(client.requests.contains("/v1/items"))
    XCTAssertTrue(client.requests.contains("/v1/items/popular"))
  }
}

/// Scripted client returning deterministic responses per path.
private final class ScriptedHomeClient: HTTPClient, @unchecked Sendable {
  private(set) var requests: [String] = []

  private var popular: PaginatedData<MediaItem> {
    PaginatedData(
      items: [MediaItem.mock(id: 100), MediaItem.mock(id: 101)],
      pagination: Pagination(total: 2, current: 1, perpage: 2))
  }

  private var fresh: PaginatedData<MediaItem> {
    PaginatedData(
      items: [MediaItem.mock(id: 1), MediaItem.mock(id: 2)],
      pagination: Pagination(total: 2, current: 1, perpage: 2))
  }

  private var watching: ArrayData<WatchingSerial> {
    ArrayData(items: [.mock(id: 50, new: 2)])
  }

  func performRequest<U: Decodable>(
    with requestData: Endpoint,
    decodingType: U.Type,
    forceRefresh: Bool
  ) async throws -> U {
    requests.append(requestData.path)
    switch requestData.path {
    case "/v1/items":
      return fresh as! U
    case "/v1/items/popular":
      return popular as! U
    case "/v1/watching/serials":
      return watching as! U
    default:
      throw APIClientError.invalidRequest("unexpected path \(requestData.path)")
    }
  }

  func clearCache() {}
}
