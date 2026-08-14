import XCTest
import KinoPubBackend
import KinoPubDomain
@testable import KinoPubData

final class EpisodeRepositoryAdapterTests: XCTestCase {
  func testEpisodesMapSeasonsFromDetails() async throws {
    let json = """
    {"item": {
      "id": 9, "type": "serial", "subtype": "tv", "title": "Series / S", "year": 2022,
      "cast": "", "director": "", "genres": [], "countries": [], "voice": null,
      "duration": {"average": 0, "total": 500}, "langs": 0, "quality": 0, "plot": "",
      "imdb": null, "imdb_rating": null, "imdb_votes": null, "kinopoisk": null,
      "kinopoisk_rating": null, "kinopoisk_votes": null, "rating": 0, "rating_votes": 0,
      "rating_percentage": 0, "views": 0, "comments": 0,
      "posters": {"small": "", "medium": "", "big": "", "wide": null},
      "trailer": null, "finished": true, "advert": false, "poor_quality": false,
      "created_at": null, "updated_at": null, "in_watchlist": null, "subscribed": null,
      "ac3": null, "bookmarks": null,
      "seasons": [
        {"id": 1, "title": "", "number": 1, "watching": {"status": 0, "time": 0},
         "mediaId": 9,
         "episodes": [
           {"id": 11, "title": "E1", "thumbnail": "", "duration": 1200, "tracks": 1,
            "number": 1, "ac3": 0, "audios": [], "watched": 0,
            "watching": {"status": 0, "time": 0}, "subtitles": [], "files": []},
           {"id": 12, "title": "E2", "thumbnail": "", "duration": 1100, "tracks": 1,
            "number": 2, "ac3": 0, "audios": [], "watched": 1,
            "watching": {"status": 0, "time": 0}, "subtitles": [], "files": []}
         ]}
      ],
      "videos": null, "skeleton": false
    }}
    """
    let response = try JSONDecoder().decode(
      SingleItemData<MediaItem>.self,
      from: Data(json.utf8))
    let client = HTTPClientStub(response: response)

    let seasons = try await EpisodeRepositoryAdapter(client: client)
      .episodes(for: ContentID(provider: .kinoPub, integerValue: 9)!)

    XCTAssertEqual(seasons.count, 1)
    XCTAssertEqual(seasons.first?.episodes.count, 2)
    XCTAssertEqual(seasons.first?.episodes.first?.id,
                   EpisodeID(provider: .kinoPub, integerValue: 11))
    XCTAssertTrue(seasons.first?.episodes[1].watched == true)
    XCTAssertEqual(seasons.first?.episodes[1].durationSeconds, 1_100)
    XCTAssertTrue(client.lastRequest is ItemDetailsRequest)
  }

  func testMovieHasNoSeasons() async throws {
    let response = SingleItemData<MediaItem>.mock(data: MediaItem.mock(id: 3))
    let client = HTTPClientStub(response: response)

    let seasons = try await EpisodeRepositoryAdapter(client: client)
      .episodes(for: ContentID(provider: .kinoPub, integerValue: 3)!)

    XCTAssertTrue(seasons.isEmpty)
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
