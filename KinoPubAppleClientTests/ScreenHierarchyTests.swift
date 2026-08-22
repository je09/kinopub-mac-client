import XCTest
import ViewInspector
import KinoPubBackend
import KinoPubDomain
@testable import KinoPub

@MainActor
final class ScreenHierarchyTests: XCTestCase {
  func testPreviewCompositionBuildsFeatureModelsWithoutLiveCapabilities() async throws {
    let dependencies = AppDependencies.preview()
    let features = dependencies.featureFactories

    XCTAssertFalse(dependencies.notificationCenter === NotificationCenter.default)
    XCTAssertEqual(dependencies.imageCacheActions.diskUsageBytes(), 0)
    XCTAssertFalse(dependencies.remoteVideoPlaybackEnabled)

    _ = features.auth.makeModel()
    _ = features.browse.makeSearchModel()
    _ = features.browse.makeHomeModel()
    _ = features.browse.makeCatalog()
    _ = features.browse.makeFilterModel(kind: .movie, initialFilter: nil)
    _ = features.browse.makeSportModel()
    _ = features.browse.makeCollectionsModel()
    _ = features.browse.makeCollectionDetailModel(
      try XCTUnwrap(CuratedCollection(id: 1, title: "Fixture")))
    _ = features.browse.makeWatchingModel(tab: .newEpisodes)
    _ = features.library.makeBookmarksCatalog()
    _ = features.library.makeBookmarkModel(try XCTUnwrap(
      BookmarkFolderID(provider: .kinoPub, integerValue: 1).flatMap {
        LibraryFolder(id: $0, title: "Fixture")
      }))
    _ = features.library.makeHistoryModel()
    let contentID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 1))
    let summary = try XCTUnwrap(MediaSummary(
      id: contentID,
      title: "Fixture",
      year: 2026,
      type: "movie",
      cast: "",
      director: "",
      genres: [],
      posters: PosterSet(small: "", medium: "")))
    _ = features.library.makeBookmarkActionModel(item: summary)
    _ = features.downloads.makeCatalog()
    _ = features.downloads.makeStorageStore()
    _ = features.profile.makeProfileModel()
    _ = features.profile.makeDeviceSettingsModel()
    _ = features.profile.makeDevicesModel()
    _ = features.media.makeMediaItemModel(id: 1)
    _ = features.media.makeCommentsStore(mediaID: 1)
    _ = features.media.makePlayerManager(
      item: PlaybackItem(
        contentID: ContentID(provider: .kinoPub, integerValue: 1)!,
        transportID: 1,
        episodeID: nil,
        episodeNumber: nil,
        seasonNumber: nil,
        title: "Test",
        subtitle: nil,
        files: [],
        trailerURL: nil,
        isThreeDimensional: false),
      mode: .media)

    let remoteURL = try XCTUnwrap(URL(string: "https://production.invalid/poster.jpg"))
    let loadedImage = await dependencies.imageLoader.image(for: remoteURL)
    XCTAssertNil(loadedImage)
  }

  func testMediaDetailRouteResolvesProviderInComposition() async throws {
    let dependencies = AppDependencies.preview()
    let features = dependencies.featureFactories

    let kinoPubID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 1))
    let anime365ID = try XCTUnwrap(ContentID(provider: .anime365, integerValue: 1))

    let kinoPubRoute = features.media.makeMediaDetailRoute(for: kinoPubID)
    let animeRoute = features.media.makeMediaDetailRoute(for: anime365ID)

    guard case .legacy = kinoPubRoute else {
      XCTFail("Expected kino.pub route to resolve to the legacy detail model")
      return
    }
    guard case .legacy = animeRoute else {
      XCTFail("Expected anime365 route to resolve to the legacy detail model")
      return
    }
  }

  func testSearchRendersAccessibilityEnvironment() throws {
    let dependencies = AppDependencies.preview()
    let view = SearchView(
      model: dependencies.featureFactories.browse.makeSearchModel()
    )
    .appPreviewEnvironment(dependencies)
    .environment(\.dynamicTypeSize, .accessibility5)
    .environment(\.colorScheme, .light)

    // `.searchable` is native toolbar chrome rather than an inspectable child TextField.
    XCTAssertNoThrow(try view.inspect())
  }

  func testAppleTVSidebarKeepsPrimaryNavigationCompact() {
    XCTAssertEqual(
      SidebarItem.appleTVPrimary.map(\.id),
      [SidebarItem.search.id, SidebarItem.new.id])
    XCTAssertEqual(
      SidebarItem.appleTVLibrary.map(\.id),
      [
        SidebarItem.newEpisodes.id,
        SidebarItem.watching.id,
        SidebarItem.history.id,
        SidebarItem.category(.movie).id,
        SidebarItem.category(.serial).id,
        SidebarItem.bookmarks.id,
        SidebarItem.downloads.id,
      ])
    XCTAssertEqual(SidebarItem.category(.serial).title, "TV Shows")

    let movedToHome = Set(
      SidebarItem.homeLibrary
      + SidebarItem.libraryCategories.dropFirst(2).map { .category($0) }
      + CatalogPreset.visible.map { .preset($0) }
      + [.sport, .collections])
    XCTAssertTrue(movedToHome.contains(.bookmarks))
    XCTAssertTrue(movedToHome.contains(.history))
    XCTAssertTrue(movedToHome.contains(.sport))
    XCTAssertTrue(movedToHome.contains(.collections))
  }

  func testAuthLoadingHierarchyExposesScreenAndLoadingState() throws {
    let errorHandler = ErrorHandler()
    let model = makeAuthModel(errorHandler: errorHandler)
    let view = AuthView(model: model).environmentObject(errorHandler)
    
    XCTAssertNoThrow(try view.inspect().find(text: "Requesting a device code…"))
    XCTAssertNoThrow(try view.inspect().find(text: "Open Activation Page"))
  }
  
  /// Home must offer its two skeleton shelves before any feed data arrives, so the screen has shape
  /// while loading instead of collapsing to an empty scroll view.
  ///
  /// Asserted on the model rather than on rendered `HomeView` text: ViewInspector injects
  /// `@EnvironmentObject`s by scanning a view's raw bytes for a zeroed slot and speculatively
  /// writing into each candidate (`EnvironmentInjection.swift`, unchanged through 0.10.3). On
  /// `HomeView` it guesses wrong, corrupts a property, and segfaults on the next reflection — and
  /// whether it guesses wrong depends on unrelated allocation layout, so adding a stored property
  /// anywhere in `AppDependencies` used to flip this test between passing and crashing the suite.
  func testHomeLoadingStateOffersSkeletonShelves() {
    let dependencies = AppDependencies.preview()
    let model = HomeModel(
      homeFeedRepository: HomeFeedRepositoryStub(),
      authState: AuthState(
        authService: AuthorizationServiceMock(),
        accessTokenService: AccessTokenServiceMock(),
        deviceService: DeviceServiceMock()),
      errorHandler: ErrorHandler(),
      settings: dependencies.homeBrowseSettings,
      homeCache: HomeFeedCache(
        directory: FileManager.default.temporaryDirectory
          .appendingPathComponent("HomeFeedCacheTests-\(UUID().uuidString)")))

    XCTAssertEqual(model.shelves.map(\.title), ["New Movies".localized, "New Series".localized])
    // Placeholder rows are what the shelf renders as redacted cards; an empty shelf draws nothing.
    XCTAssertTrue(model.shelves.allSatisfy { !$0.items.isEmpty })
  }
  
  func testAuthLoadedHierarchyExposesCodeAndActivationAction() throws {
    let errorHandler = ErrorHandler()
    let model = makeAuthModel(errorHandler: errorHandler)
    model.deviceCode = "ABCD-1234"
    model.verificationURL = "https://example.invalid/device"
    let view = AuthView(model: model).environmentObject(errorHandler)
    
    let code = try view.inspect().find(text: "ABCD-1234")
    XCTAssertEqual(try code.string(), "ABCD-1234")
    XCTAssertNoThrow(try view.inspect().find(button: "Open Activation Page"))
  }
  
  private func makeAuthModel(errorHandler: ErrorHandler) -> AuthModel {
    AuthModel(
      authService: AuthorizationServiceMock(),
      authState: AuthState(
        authService: AuthorizationServiceMock(),
        accessTokenService: AccessTokenServiceMock(),
        deviceService: DeviceServiceMock()
      ),
      errorHandler: errorHandler,
      platform: .disabled,
      pollingClock: .disabled(at: Date(timeIntervalSince1970: 1_700_000_000))
    )
  }
}

final class MediaRouteTests: XCTestCase {
  func testContentRouteQualifiesLegacyDTOID() throws {
    let route = MediaRoute.content(for: MediaItem.mock(id: 42))

    guard case .content(let contentID) = route else {
      XCTFail("Expected content route")
      return
    }
    XCTAssertEqual(contentID.provider, .kinoPub)
    XCTAssertEqual(contentID.integerValue, 42)
  }

  func testContentRouteQualifiesNumericID() throws {
    let route = MediaRoute.content(forID: 7)

    guard case .content(let contentID) = route else {
      XCTFail("Expected content route")
      return
    }
    XCTAssertEqual(contentID.integerValue, 7)
  }
}
