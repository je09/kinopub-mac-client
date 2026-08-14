import XCTest
import KinoPubBackend
import KinoPubDomain
@testable import KinoPubData

final class CollectionsRepositoryAdapterTests: XCTestCase {
  func testCollectionsMapsTransportPageAndSort() async throws {
    let client = CollectionsHTTPClientStub(
      response: CollectionsData(
        collections: [
          Collection(id: 3, title: " Picks ", watchers: 8, views: 13, updated: 100, itemsCount: 2),
          Collection(id: 0, title: "invalid"),
        ],
        pagination: Pagination(total: 4, current: 2, perpage: 20)
      ))

    let page = try await CollectionsRepositoryAdapter(client: client)
      .collections(page: 2, sort: .popular)

    XCTAssertTrue(client.lastRequest is CollectionsRequest)
    XCTAssertEqual(client.lastRequest?.parameters?["sort"]?.encodedValue, "watchers-")
    XCTAssertEqual(page.items.map(\.id), [3])
    XCTAssertEqual(page.items[0].title, "Picks")
    XCTAssertEqual(page.items[0].updatedAt, Date(timeIntervalSince1970: 100))
    XCTAssertEqual(page.total, 4)
    XCTAssertEqual(page.current, 2)
  }

  func testCollectionMapsMetadataItemsAndFallbackPagination() async throws {
    let client = CollectionsHTTPClientStub(
      response: CollectionItemsData(
        collection: Collection(id: 5, title: "Sci-Fi"),
        items: [MediaItem.mock(id: 11), MediaItem.mock(id: 12)]
      ))

    let contents = try await CollectionsRepositoryAdapter(client: client)
      .collection(id: 5, page: nil)

    XCTAssertTrue(client.lastRequest is CollectionViewRequest)
    XCTAssertEqual(contents.collection?.title, "Sci-Fi")
    XCTAssertEqual(contents.items.items.map(\.id.integerValue), [11, 12])
    XCTAssertTrue(contents.items.items.allSatisfy { $0.id.provider == .kinoPub })
    XCTAssertEqual(contents.items.current, 1)
    XCTAssertEqual(contents.items.total, 1)
    XCTAssertEqual(contents.items.perPage, 2)
  }
}

private final class CollectionsHTTPClientStub<Response: Decodable>: HTTPClient, @unchecked Sendable {
  private let response: Response
  private(set) var lastRequest: (any Endpoint)?

  init(response: Response) {
    self.response = response
  }

  func performRequest<T: Decodable>(
    with requestData: Endpoint,
    decodingType: T.Type,
    forceRefresh: Bool
  ) async throws -> T {
    lastRequest = requestData
    guard let response = response as? T else {
      throw APIClientError.invalidRequest("stub response type mismatch")
    }
    return response
  }

  func clearCache() {}
}
