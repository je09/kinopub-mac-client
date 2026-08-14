import XCTest
import KinoPubBackend
import KinoPubDomain
@testable import KinoPubData

final class KinoPubMediaMapperTests: XCTestCase {
  func testMapsSeriesDetailsWithSeasonsAndEpisodes() throws {
    let dto = MediaItem.mock(id: 42)
    var series = dto
    // Use reflection-free construction: MediaItem has no public mutator, so rebuild via JSON.
    let json = """
    {
      "id": 42, "type": "serial", "subtype": "tv", "title": "Стражи / Guardians",
      "year": 2023, "cast": "A, B", "director": "C", "genres": [],
      "countries": [], "voice": null, "duration": {"average": 0, "total": 230},
      "langs": 0, "quality": 0, "plot": "Plot", "imdb": 42, "imdb_rating": 8.1,
      "imdb_votes": 100, "kinopoisk": null, "kinopoisk_rating": null,
      "kinopoisk_votes": null, "rating": 0, "rating_votes": 0, "rating_percentage": 0,
      "views": 1, "comments": 0,
      "posters": {"small": "https://cdn.example/s.jpg", "medium": "https://cdn.example/m.jpg",
                  "big": "https://cdn.example/b.jpg", "wide": "https://cdn.example/w.jpg"},
      "trailer": null, "finished": true, "advert": false, "poor_quality": false,
      "created_at": null, "updated_at": null, "in_watchlist": false, "subscribed": null,
      "ac3": null, "bookmarks": null,
      "seasons": [
        {"id": 1, "title": "", "number": 1, "watching": {"status": 0, "time": 0},
         "mediaId": 42,
         "episodes": [
           {"id": 100, "title": "", "thumbnail": "https://cdn.example/ep.jpg", "duration": 1400,
            "tracks": 1, "number": 1, "ac3": 0, "audios": [], "watched": 0,
            "watching": {"status": 0, "time": 0}, "subtitles": [], "files": []}
         ]}
      ],
      "videos": null, "skeleton": false
    }
    """.data(using: .utf8)!
    let decoded = try JSONDecoder().decode(MediaItem.self, from: json)

    let details = try XCTUnwrap(KinoPubMediaMapper.mapDetails(decoded))

    XCTAssertEqual(details.contentID, ContentID(provider: .kinoPub, integerValue: 42))
    XCTAssertTrue(details.kind.isSeries)
    XCTAssertEqual(details.localizedTitle, "Стражи")
    XCTAssertEqual(details.originalTitle, "Guardians")
    XCTAssertEqual(details.metadata.year, 2023)
    XCTAssertEqual(details.metadata.rating, 8.1)
    XCTAssertEqual(details.metadata.externalIDs.imdb, "42")
    XCTAssertEqual(details.seasons.count, 1)
    XCTAssertEqual(details.seasons.first?.episodes.first?.id,
                   EpisodeID(provider: .kinoPub, integerValue: 100))
    XCTAssertEqual(details.artwork.medium?.absoluteString, "https://cdn.example/m.jpg")
  }

  func testMapsMovieWithVideosAndNoSeasons() throws {
    let json = """
    {
      "id": 7, "type": "movie", "subtype": "movie", "title": "Title",
      "year": 0, "cast": "", "director": "", "genres": [], "countries": [],
      "voice": null, "duration": {"average": 0, "total": 100}, "langs": 0, "quality": 0,
      "plot": "", "imdb": null, "imdb_rating": null, "imdb_votes": null,
      "kinopoisk": null, "kinopoisk_rating": null, "kinopoisk_votes": null,
      "rating": 0, "rating_votes": 0, "rating_percentage": 0, "views": 0, "comments": 0,
      "posters": {"small": "", "medium": "", "big": "", "wide": null},
      "trailer": null, "finished": false, "advert": false, "poor_quality": false,
      "created_at": null, "updated_at": null, "in_watchlist": null, "subscribed": null,
      "ac3": null, "bookmarks": null, "seasons": null,
      "videos": [
        {"id": 1, "title": "T", "thumbnail": "", "duration": 100, "tracks": 1,
         "number": 1, "ac3": 0, "audios": [], "watched": 0,
         "watching": {"status": 0, "time": 0}, "subtitles": [], "files": []}
      ],
      "skeleton": false
    }
    """.data(using: .utf8)!
    let decoded = try JSONDecoder().decode(MediaItem.self, from: json)

    let details = try XCTUnwrap(KinoPubMediaMapper.mapDetails(decoded))

    XCTAssertFalse(details.kind.isSeries)
    XCTAssertNil(details.metadata.year)
    XCTAssertNil(details.metadata.plot)
    XCTAssertTrue(details.seasons.isEmpty)
    XCTAssertEqual(details.videos.count, 1)
    XCTAssertNil(details.artwork.cardURL)
  }

  func testMalformedURLsBecomeNil() throws {
    let json = """
    {"id": 1, "type": "movie", "subtype": "", "title": "T", "year": 0,
     "cast": "", "director": "", "genres": [], "countries": [], "voice": null,
     "duration": {"average": 0, "total": 0}, "langs": 0, "quality": 0, "plot": "",
     "imdb": null, "imdb_rating": null, "imdb_votes": null, "kinopoisk": null,
     "kinopoisk_rating": null, "kinopoisk_votes": null, "rating": 0, "rating_votes": 0,
     "rating_percentage": 0, "views": 0, "comments": 0,
     "posters": {"small": "not a url", "medium": "", "big": "", "wide": null},
     "trailer": {"id": 1, "file": "", "url": "ftp://bad"}, "finished": false,
     "advert": false, "poor_quality": false, "created_at": null, "updated_at": null,
     "in_watchlist": null, "subscribed": null, "ac3": null, "bookmarks": null,
     "seasons": null, "videos": null, "skeleton": false}
    """.data(using: .utf8)!
    let decoded = try JSONDecoder().decode(MediaItem.self, from: json)

    let details = try XCTUnwrap(KinoPubMediaMapper.mapDetails(decoded))

    XCTAssertNil(details.artwork.cardURL)
    XCTAssertNil(details.trailerURL)
  }
}
