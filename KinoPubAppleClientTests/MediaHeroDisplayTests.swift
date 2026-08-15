import XCTest
import KinoPubBackend
import KinoPubData
import KinoPubDomain
@testable import KinoPub

@MainActor
final class MediaHeroDisplayTests: XCTestCase {
  private func makeModel() -> MediaItemModel {
    AppDependencies.preview().featureFactories.media.makeMediaItemModel(id: MediaItem.mock().id)
  }

  func testSkeletonHeroDisplayHasStableValues() {
    let model = makeModel()
    let display = model.heroDisplay

    // Before the item loads the hero renders the placeholder shell (empty, skeleton-redacted).
    XCTAssertEqual(display.localizedTitle, "")
    XCTAssertFalse(display.isSeries)
    XCTAssertNil(display.qualityBadge)
    XCTAssertNil(display.kinopubRating)
  }

  func testHeroDisplayReadsDomainProjection() async throws {
    let details = try XCTUnwrap(KinoPubMediaMapper.mapDetails(MediaItem.mock()))

    let display = MediaHeroDisplay(details: details)

    XCTAssertEqual(display.localizedTitle, details.localizedTitle)
    XCTAssertEqual(display.imdbRating, 8.1)
    XCTAssertEqual(display.kinopoiskRating, 8.3)
    XCTAssertEqual(display.malRating, details.metadata.malRating)
    XCTAssertEqual(display.genreLine, "Comedy · Action · Fantastic · Adventure")
    XCTAssertFalse(display.plot.isEmpty)
  }

  func testGenreLineIncludesGenresForSeries() async throws {
    let json = """
    {"id": 1, "type": "serial", "subtype": "tv", "title": "S / S", "year": 2022,
     "cast": "", "director": "", "genres": [{"id": 1, "title": "Action"}],
     "countries": [], "voice": null, "duration": {"average": 0, "total": 0},
     "langs": 0, "quality": 0, "plot": "", "imdb": null, "imdb_rating": null,
     "imdb_votes": null, "kinopoisk": null, "kinopoisk_rating": null,
     "kinopoisk_votes": null, "rating": 0, "rating_votes": 0, "rating_percentage": 0,
     "views": 0, "comments": 0, "posters": {"small": "", "medium": "", "big": "", "wide": null},
     "trailer": null, "finished": true, "advert": false, "poor_quality": false,
     "created_at": null, "updated_at": null, "in_watchlist": null, "subscribed": null,
     "ac3": null, "bookmarks": null, "seasons": null, "videos": null, "skeleton": false}
    """
    let dto = try JSONDecoder().decode(MediaItem.self, from: Data(json.utf8))
    let details = try XCTUnwrap(KinoPubMediaMapper.mapDetails(dto))
    let display = MediaHeroDisplay(details: details)

    XCTAssertTrue(display.isSeries)
    XCTAssertEqual(display.genreLine, "Serial · Action")
  }
}
