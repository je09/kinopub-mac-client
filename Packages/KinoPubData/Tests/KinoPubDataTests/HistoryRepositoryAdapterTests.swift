import XCTest
import KinoPubBackend
import KinoPubDomain
@testable import KinoPubData

final class HistoryRepositoryAdapterTests: XCTestCase {
  private func makeItem(id: Int, type: String = "movie") throws -> MediaItem {
    var json = """
    {"id": \(id), "type": "\(type)", "subtype": "", "title": "Title \(id)", "year": 2024,
     "cast": "", "director": "", "genres": [], "countries": [], "voice": null,
     "duration": {"average": 0, "total": 100}, "langs": 0, "quality": 0, "plot": "",
     "imdb": null, "imdb_rating": null, "imdb_votes": null, "kinopoisk": null,
     "kinopoisk_rating": null, "kinopoisk_votes": null, "rating": 0, "rating_votes": 0,
     "rating_percentage": 0, "views": 0, "comments": 0,
     "posters": {"small": "https://cdn.example/s.jpg", "medium": "https://cdn.example/m.jpg",
                 "big": "https://cdn.example/b.jpg", "wide": null},
     "trailer": null, "finished": true, "advert": false, "poor_quality": false,
     "created_at": null, "updated_at": null, "in_watchlist": null, "subscribed": null,
     "ac3": null, "bookmarks": null, "seasons": null, "videos": null, "skeleton": false}
    """
    return try JSONDecoder().decode(MediaItem.self, from: Data(json.utf8))
  }

  func testHistoryMapsEntriesAndPagination() async throws {
    let history = [
      HistoryItem(
        time: nil, counter: nil, firstSeen: 100, lastSeen: 200,
        item: try makeItem(id: 1, type: "serial"),
        media: HistoryMedia(id: 11, title: nil, number: 2, seasonNumber: 1)),
      HistoryItem(
        time: nil, counter: nil, firstSeen: 300, lastSeen: nil,
        item: try makeItem(id: 2, type: "serial"),
        media: nil),
    ]
    let client = HTTPClientStub(
      response: HistoryData(history: history, pagination: Pagination(total: 5, current: 1, perpage: 2)))

    let page = try await HistoryRepositoryAdapter(client: client).history(page: 1)

    XCTAssertEqual(page.entries.count, 2)
    XCTAssertEqual(page.entries[0].contentID.integerValue, 1)
    XCTAssertEqual(page.entries[0].episodeSubtitle, "S1 · E2")
    XCTAssertEqual(page.entries[0].lastSeen?.timeIntervalSince1970, 200)
    XCTAssertEqual(page.entries[1].mediaID, nil)
    XCTAssertEqual(page.total, 5)
    XCTAssertTrue(page.hasMore)
    XCTAssertTrue(client.lastRequest is HistoryRequest)
  }

  func testClearUsesMediaScopeWhenMediaPresent() async throws {
    let client = HTTPClientStub(response: EmptyResponseData())
    let entry = HistoryEntry(
      contentID: ContentID(provider: .kinoPub, integerValue: 7)!,
      kind: MediaKind(rawType: "serial"),
      localizedTitle: "S",
      originalTitle: "S",
      mediaID: 55)

    try await HistoryRepositoryAdapter(client: client).clear(entry)

    let request = client.lastRequest as? ClearHistoryRequest
    XCTAssertEqual(request?.scope, .media)
    XCTAssertEqual(request?.id, 55)
  }

  func testClearFallsBackToItemScope() async throws {
    let client = HTTPClientStub(response: EmptyResponseData())
    let entry = HistoryEntry(
      contentID: ContentID(provider: .kinoPub, integerValue: 7)!,
      kind: MediaKind(rawType: "movie"),
      localizedTitle: "M",
      originalTitle: "M")

    try await HistoryRepositoryAdapter(client: client).clear(entry)

    let request = client.lastRequest as? ClearHistoryRequest
    XCTAssertEqual(request?.scope, .item)
    XCTAssertEqual(request?.id, 7)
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
