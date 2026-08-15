import XCTest
import KinoPubBackend
import KinoPubDomain
@testable import KinoPubData

final class PlayableItemMappingTests: XCTestCase {
  func testMapsMovieWithFiles() throws {
    let item = try XCTUnwrap(MediaItem.jsonFixture(id: 7, type: "movie", episodes: false))

    let playable = try XCTUnwrap(PlayableItemMapping.map(item))

    XCTAssertEqual(playable.contentID, ContentID(provider: .kinoPub, integerValue: 7))
    XCTAssertNil(playable.episodeID)
    XCTAssertFalse(playable.isThreeDimensional)
    XCTAssertEqual(playable.title, "Guardians")
    XCTAssertEqual(playable.files.count, 1)
    let file = try XCTUnwrap(playable.files.first)
    XCTAssertEqual(file.quality, "1080p")
    XCTAssertEqual(file.height, 1080)
    XCTAssertEqual(file.httpURL, "https://cdn.example/file.mp4")
    XCTAssertEqual(file.hls4URL, "https://cdn.example/hls4/master.m3u8")
    XCTAssertEqual(file.filePath, "/media/7/1080")
  }

  func testMapsEpisodeWithParentContext() throws {
    let item = try XCTUnwrap(MediaItem.jsonFixture(id: 9, type: "serial", episodes: true))

    let serial = try XCTUnwrap(item)
    let episode = try XCTUnwrap(serial.seasons?.first?.episodes.first)
    let playable = try XCTUnwrap(PlayableItemMapping.map(episode, in: serial))

    XCTAssertEqual(playable.contentID, ContentID(provider: .kinoPub, integerValue: 9))
    XCTAssertEqual(playable.episodeID, EpisodeID(provider: .kinoPub, integerValue: 101))
    XCTAssertEqual(playable.transportID, 101)
    XCTAssertTrue(playable.subtitle?.contains("S1E1") == true)
    XCTAssertEqual(playable.files.first?.httpURL, "https://cdn.example/episode.mp4")
  }

  func testThreeDMovieFlagged() throws {
    let item = try XCTUnwrap(MediaItem.jsonFixture(id: 8, type: "3D", episodes: false))
    let playable = try XCTUnwrap(PlayableItemMapping.map(item))
    XCTAssertTrue(playable.isThreeDimensional)
  }
}

private extension MediaItem {
  static func jsonFixture(id: Int, type: String, episodes: Bool) -> MediaItem? {
    let episodesJSON = episodes ? """
      "seasons": [
        {"id": 1, "title": "", "number": 1, "watching": {"status": 0, "time": 0},
         "mediaId": 9,
         "episodes": [
           {"id": 101, "title": "Episode One", "thumbnail": "https://cdn.example/ep.jpg",
            "duration": 1400, "tracks": 1, "number": 1, "ac3": 0, "audios": [],
            "watched": 0, "watching": {"status": 0, "time": 0}, "subtitles": [],
            "files": [
              {"codec": "h264", "w": 1920, "h": 1080, "quality": "1080p", "quality_id": 4,
               "file": "/media/9/1080",
               "url": {"http": "https://cdn.example/episode.mp4", "hls": "", "hls4": "https://cdn.example/hls4/ep.m3u8", "hls2": ""}}
            ]}
         ]}
      ],
      """ : """
      "videos": [
        {"id": 77, "title": "Movie video", "thumbnail": "", "duration": 9000, "tracks": 1,
         "number": 1, "ac3": 0, "audios": [], "watched": 0,
         "watching": {"status": 0, "time": 0}, "subtitles": [],
         "files": [
           {"codec": "h264", "w": 1920, "h": 1080, "quality": "1080p", "quality_id": 4,
            "file": "/media/7/1080",
            "url": {"http": "https://cdn.example/file.mp4", "hls": "", "hls4": "https://cdn.example/hls4/master.m3u8", "hls2": ""}}
         ]}
      ],
      """
    let json = """
    {
      "id": \(id), "type": "\(type)", "subtype": "\(type)", "title": "Guardians",
      "year": 2023, "cast": "A", "director": "B", "genres": [], "countries": [],
      "voice": null, "duration": {"average": 0, "total": 230}, "langs": 0,
      "quality": 1080, "plot": "Plot", "imdb": 0, "imdb_rating": 8.1,
      "imdb_votes": 0, "kinopoisk": null, "kinopoisk_rating": null,
      "kinopoisk_votes": 0, "rating": 0, "rating_votes": 0, "rating_percentage": 0,
      "views": 1, "comments": 0,
      "posters": {"small": "", "medium": "https://cdn.example/m.jpg", "big": "", "wide": ""},
      "trailer": null, "finished": true, "advert": false, "poor_quality": false,
      "created_at": null, "updated_at": null, "in_watchlist": false, "subscribed": null,
      "ac3": 0, "bookmarks": null,
      \(episodesJSON)
      "skeleton": false
    }
    """.data(using: .utf8)!
    return try? JSONDecoder().decode(MediaItem.self, from: json)
  }
}
