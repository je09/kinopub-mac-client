import XCTest
import KinoPubBackend
import KinoPubData
@testable import KinoPub

@MainActor
final class MediaMetadataDisplayTests: XCTestCase {
  private func makeModel() -> MediaItemModel {
    let model = AppDependencies.preview().featureFactories.media.makeMediaItemModel(id: MediaItem.mock().id)
    if let details = KinoPubMediaMapper.mapDetails(MediaItem.mock()) {
      model.injectDetails(details)
    }
    return model
  }

  func testBuildsRatingsYearStatusAndVoice() {
    let model = makeModel()
    let display = model.metadataDisplay(usesSidebar: true) { _ in }

    XCTAssertEqual(display.year, 2023)
    XCTAssertEqual(display.ratings.imdbScore, 8.1)
    XCTAssertNil(display.ratings.kinopubScore)  // mock has rating_percentage 0
    XCTAssertEqual(display.ratings.kinopoiskScore ?? 0, 8.3, accuracy: 0.001)
    XCTAssertEqual(display.ratings.kinopubVotes, 0)
    XCTAssertTrue(display.isSeries == false)
    XCTAssertNil(display.status)
    XCTAssertTrue(display.voice?.isEmpty == false)
    XCTAssertNil(display.yearFacet?.route)
    XCTAssertNotNil(display.yearFacet?.action)
    XCTAssertEqual(display.directors.first?.title, "Джеймс Ганн")
  }

  func testNonSidebarFacetsExposeRoutesInsteadOfActions() {
    let model = makeModel()
    let display = model.metadataDisplay(usesSidebar: false) { _ in }

    XCTAssertNil(display.yearFacet?.action)
    XCTAssertNotNil(display.yearFacet?.route)
    XCTAssertFalse(display.countries.isEmpty)
    XCTAssertNotNil(display.countries.first?.route)
    XCTAssertNil(display.countries.first?.action)
  }
}

@MainActor
final class MediaDescriptionDisplayTests: XCTestCase {
  private func makeModel() -> MediaItemModel {
    let model = AppDependencies.preview().featureFactories.media.makeMediaItemModel(id: MediaItem.mock().id)
    if let details = KinoPubMediaMapper.mapDetails(MediaItem.mock()) {
      model.injectDetails(details)
    }
    return model
  }

  func testBuildsPlotAndGenreFacets() {
    let model = makeModel()
    let display = model.mediaDescriptionDisplay(usesSidebar: false) { _ in }

    XCTAssertFalse(display.plot.isEmpty)
    XCTAssertEqual(display.genres.count, 4)  // mock genres: Comedy/Action/Fantastic/Adventure
    XCTAssertNotNil(display.genres.first?.route)
    XCTAssertNil(display.genres.first?.action)
  }

  func testSidebarGenresUseActionsInsteadOfRoutes() {
    let model = makeModel()
    let display = model.mediaDescriptionDisplay(usesSidebar: true) { _ in }

    XCTAssertNil(display.genres.first?.route)
    XCTAssertNotNil(display.genres.first?.action)
  }

  func testTrailerIntentFollowsTrailerPresence() {
    let model = makeModel()
    // Mock has no trailer.
    XCTAssertNil(model.trailerIntent())
    XCTAssertNil(model.heroDisplay.trailerURL)
  }
}
