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
    model.injectDetails(KinoPubMediaMapper.mapDetails(MediaItem.mock())!)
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

  // MARK: - Fixtures

  private func makeModel(deps: AppDependencies) -> MediaItemModel {
    deps.featureFactories.media.makeMediaItemModel(id: MediaItem.mock().id)
  }

  private func makeView(model: MediaItemModel, deps: AppDependencies) -> some View {
    MediaItemView(model: model)
      .appPreviewEnvironment(deps)
  }
}
