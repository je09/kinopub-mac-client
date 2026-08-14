import XCTest
import KinoPubBackend
import KinoPubDomain
@testable import KinoPubData

final class BookmarkItemsRepositoryAdapterTests: XCTestCase {
  func testFetchesFolderItemsAndMapsSummaries() async throws {
    let response = ArrayData<MediaItem>(items: [MediaItem.mock(id: 1), MediaItem.mock(id: 2)])
    let client = HTTPClientStub(response: response)

    let items = try await BookmarkItemsRepositoryAdapter(client: client)
      .items(in: BookmarkFolderID(provider: .kinoPub, integerValue: 5)!)

    XCTAssertEqual(items.map(\.id.integerValue), [1, 2])
    XCTAssertTrue(items.allSatisfy { $0.id.provider == .kinoPub })
    XCTAssertTrue(client.lastRequest is BookmarkItemsRequest)
    XCTAssertEqual(client.lastRequest?.path, "/v1/bookmarks/5")
  }

  func testRejectsOtherProviders() async {
    let client = HTTPClientStub(response: ArrayData<MediaItem>(items: []))

    do {
      _ = try await BookmarkItemsRepositoryAdapter(client: client)
        .items(in: BookmarkFolderID(provider: .anime365, integerValue: 5)!)
      XCTFail("Expected error")
    } catch {
      // Expected: provider dispatch stays in the adapter.
    }
  }
}

private final class HTTPClientStub<T: Decodable>: HTTPClient, @unchecked Sendable {
  private let response: T
  private(set) var lastRequest: (any Endpoint)?

  init(response: T) {
    self.response = response
  }

  func performRequest<U: Decodable>(
    with requestData: Endpoint,
    decodingType: U.Type,
    forceRefresh: Bool
  ) async throws -> U {
    lastRequest = requestData
    guard let response = response as? U else {
      throw APIClientError.invalidRequest("stub response type mismatch")
    }
    return response
  }

  func clearCache() {}
}
