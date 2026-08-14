import XCTest
import KinoPubBackend
import KinoPubDomain
@testable import KinoPubData

final class MediaDetailsRepositoryAdapterTests: XCTestCase {
  func testDetailsRouteThroughItemRequestAndMap() async throws {
    let json = """
    {"item": {
      "id": 42, "type": "serial", "subtype": "tv", "title": "Стражи / Guardians",
      "year": 2023, "cast": "A", "director": "B", "genres": [], "countries": [],
      "voice": null, "duration": {"average": 0, "total": 230}, "langs": 0, "quality": 0,
      "plot": "Plot", "imdb": null, "imdb_rating": null, "imdb_votes": null,
      "kinopoisk": null, "kinopoisk_rating": null, "kinopoisk_votes": null,
      "rating": 0, "rating_votes": 0, "rating_percentage": 0, "views": 0, "comments": 0,
      "posters": {"small": "https://cdn.example/s.jpg", "medium": "https://cdn.example/m.jpg",
                  "big": "https://cdn.example/b.jpg", "wide": null},
      "trailer": null, "finished": true, "advert": false, "poor_quality": false,
      "created_at": null, "updated_at": null, "in_watchlist": false, "subscribed": null,
      "ac3": null, "bookmarks": null, "seasons": null, "videos": null, "skeleton": false
    }}
    """
    let response = try JSONDecoder().decode(
      SingleItemData<MediaItem>.self,
      from: Data(json.utf8))
    let client = HTTPClientStub(response: response)

    let adapter = MediaDetailsRepositoryAdapter(client: client)
    let contentID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 42))
    let details = try await adapter.details(for: contentID)

    XCTAssertEqual(details.contentID, contentID)
    XCTAssertEqual(details.localizedTitle, "Стражи")
    XCTAssertTrue(details.kind.isSeries)
    XCTAssertTrue(client.lastRequest is ItemDetailsRequest)
    XCTAssertEqual(client.lastRequest?.path, "/v1/items/42")
  }

  func testRejectsOtherProviders() async {
    let client = HTTPClientStub(response: SingleItemData<MediaItem>.mock(data: MediaItem.mock()))
    let adapter = MediaDetailsRepositoryAdapter(client: client)
    guard let contentID = ContentID(provider: .anime365, integerValue: 42) else {
      XCTFail("Expected valid anime365 id")
      return
    }

    do {
      _ = try await adapter.details(for: contentID)
      XCTFail("Expected invalid content error")
    } catch let error as MediaError {
      guard case .invalidContent = error else {
        XCTFail("Expected invalidContent, got \(error)")
        return
      }
    } catch {
      XCTFail("Expected MediaError, got \(error)")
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
