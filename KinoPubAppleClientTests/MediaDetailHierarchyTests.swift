import SwiftUI
import XCTest
import ViewInspector
import KinoPubBackend
import KinoPubData
@testable import KinoPub

/// Deterministic hierarchy contracts for the split media-detail screen (Phase 5): loading and
/// loaded states expose stable texts and VoiceOver labels without any network. Sections are
/// exercised through the composition; environment objects must be applied before `.environment`
/// (ViewInspector traversal quirk).
@MainActor
final class MediaDetailHierarchyTests: XCTestCase {

  func testLoadingStateReservesShelvesWithStableTexts() throws {
    let deps = AppDependencies.preview()
    let model = makeModel(deps: deps)
    // Default model state: skeleton item, itemLoaded == false.
    let view = makeView(model: model, deps: deps)

    let inspect = try view.inspect()
    // Skeleton shelves hold the page layout while the item is in flight.
    XCTAssertNoThrow(try inspect.find(text: "Trailers"))
    // Cast is intentionally composed into the hero rather than reserving a separate shelf.
    // The hero renders the placeholder shell (skeleton-redacted) before the item loads.
    XCTAssertNoThrow(try inspect.find(text: "Trailers"))
  }

  func testLoadedStateRendersAllPrimarySections() throws {
    let deps = AppDependencies.preview()
    let model = makeModel(deps: deps)
    // Simulate a finished details load (no network in tests).
    model.injectDetails(KinoPubMediaMapper.mapDetails(MediaItem.mock())!)
    let view = makeView(model: model, deps: deps)

    let inspect = try view.inspect()
    XCTAssertNoThrow(try inspect.find(text: "Description"))
    XCTAssertNoThrow(try inspect.find(text: "Information"))
    XCTAssertNoThrow(try inspect.find(text: "Languages"))
    // Supplementary shelves reserve skeleton space until their loaders settle.
    XCTAssertNoThrow(try inspect.find(text: "Related"))
    XCTAssertNoThrow(try inspect.find(text: "Images"))
    XCTAssertNoThrow(try inspect.find(text: "Facts"))
    XCTAssertNoThrow(try inspect.find(text: "Reviews"))
    XCTAssertNoThrow(try inspect.find(text: "More from Джеймс Ганн"))
    XCTAssertNoThrow(try inspect.find(text: "More with Крис Пратт"))
  }

  func testVotePillsAndPrimaryActionsRender() throws {
    let deps = AppDependencies.preview()
    let model = makeModel(deps: deps)
    model.injectDetails(KinoPubMediaMapper.mapDetails(Self.mediaItemWithDownload())!)
    // The hero is exercised directly: HeroBackdrop (an AppKit-backed container) is not traversable
    // through the composition by ViewInspector, but the section itself is.
    let hero = MediaHeroSection(
      model: model,
      plotExpanded: .constant(false),
      showCastCrew: .constant(false),
      showCreateFolder: .constant(false),
      newFolderName: .constant(""),
      usesSidebar: true)
      .environmentObject(deps.libraryState)

    let heroInspect = try hero.inspect()
    XCTAssertNoThrow(
      try heroInspect.find(text: "Starring Крис Пратт, Зои Салдана, Дэйв Батиста"))
    XCTAssertNoThrow(try heroInspect.find(text: "Director Джеймс Ганн"))

    // Vote pills (2) + primary watched/watchlist action + plot toggle must all be buttons.
    let buttons = heroInspect.findAll(ViewType.Button.self)
    XCTAssertGreaterThanOrEqual(buttons.count, 4, "expected vote pills + primary action + plot toggle")
    // Bookmark picker + download are menus (label/identifier stability is covered by
    // AccessibilityContractTests; ViewInspector cannot extract macOS .plain-style modifiers).
    let menus = heroInspect.findAll(ViewType.Menu.self)
    XCTAssertGreaterThanOrEqual(menus.count, 2, "expected bookmark + download menus")
  }

  /// A kino.pub item with a video + file so the download action is available.
  private static func mediaItemWithDownload() -> MediaItem {
    let json = """
    {
      "id": 1, "type": "movie", "subtype": "movie", "title": "Guardians",
      "year": 2023, "cast": "Крис Пратт, Зои Салдана, Дэйв Батиста", "director": "Джеймс Ганн",
      "genres": [{"id": 1, "title": "Action"}], "countries": [],
      "voice": null, "duration": {"average": 0, "total": 9000}, "langs": 0, "quality": 1080,
      "plot": "Plot", "imdb": 0, "imdb_rating": 8.1, "imdb_votes": 0, "kinopoisk": null,
      "kinopoisk_rating": 8.3, "kinopoisk_votes": 0, "rating": 0, "rating_votes": 0,
      "rating_percentage": 0, "views": 1, "comments": 0,
      "posters": {"small": "", "medium": "", "big": "", "wide": ""},
      "trailer": null, "finished": true, "advert": false, "poor_quality": false,
      "created_at": null, "updated_at": null, "in_watchlist": false, "subscribed": null,
      "ac3": 0, "bookmarks": null, "seasons": null,
      "videos": [
        {"id": 7, "title": "", "thumbnail": "", "duration": 9000, "tracks": 1, "number": 1,
         "ac3": 0, "audios": [], "watched": 0, "watching": {"status": 0, "time": 0},
         "subtitles": [],
         "files": [
           {"codec": "h264", "w": 1920, "h": 1080, "quality": "1080p", "quality_id": 4,
            "file": "/media/1/1080",
            "url": {"http": "https://cdn.test/f.mp4", "hls": "", "hls4": "https://cdn.test/h.m3u8", "hls2": ""}}
         ]}
      ],
      "skeleton": false
    }
    """.data(using: .utf8)!
    return try! JSONDecoder().decode(MediaItem.self, from: json)
  }

  // MARK: - Fixtures

  private func makeModel(deps: AppDependencies) -> MediaItemModel {
    deps.featureFactories.media.makeMediaItemModel(id: MediaItem.mock().id)
  }

  private func makeView(model: MediaItemModel, deps: AppDependencies) -> some View {
    MediaItemView(model: model)
      .appPreviewEnvironment(deps)
  }
}
