//
//  FeatureFactories.swift
//  KinoPubAppleClient
//
//  Feature-scoped factories keep the composition graph out of SwiftUI views. Each factory retains
//  only the collaborators needed by its feature family; models receive required dependencies.
//

import Foundation
import SwiftUI
import KinoPubBackend
import KinoPubData
import Anime365Data
import KinoPubDomain
import KinoPubKit

private struct FeatureFactoriesKey: EnvironmentKey {
  static let defaultValue: FeatureFactories? = nil
}

extension EnvironmentValues {
  var featureFactories: FeatureFactories? {
    get { self[FeatureFactoriesKey.self] }
    set { self[FeatureFactoriesKey.self] = newValue }
  }
}

extension Optional where Wrapped == FeatureFactories {
  var requiredFeatureFactories: FeatureFactories {
    guard let value = self else {
      preconditionFailure("FeatureFactories were not injected at app/preview bootstrap")
    }
    return value
  }
}

struct FeatureFactories {
  let providerPreferenceStore: ProviderPreferenceStore
  let providerAccounts: ProviderAccounts
  let animeConfig: Anime365Config
  let auth: AuthFeatureFactory
  let browse: BrowseFeatureFactory
  let library: LibraryFeatureFactory
  let media: MediaFeatureFactory
  let downloads: DownloadsFeatureFactory
  let profile: ProfileFeatureFactory
}

struct AuthFeatureFactory {
  let authService: AuthorizationService
  let authState: AuthState
  let errorHandler: ErrorHandler
  let platform: AuthorizationPlatformServices
  let pollingClock: AuthorizationPollingClock

  @MainActor
  func makeModel() -> AuthModel {
    AuthModel(
      authService: authService,
      authState: authState,
      errorHandler: errorHandler,
      platform: platform,
      pollingClock: pollingClock)
  }
}

struct BrowseFeatureFactory {
  let contentService: VideoContentService
  let homeFeedRepository: any HomeFeedRepository
  let homeCache: HomeFeedCache
  let watchingRepository: any WatchingRepository
  /// Anime365 watching feeds (animelist + airing series); nil for previews without the provider.
  let secondaryWatching: Anime365WatchingRepository?
  /// Suppresses the secondary provider's contributions while it is signed out.
  var providerGate: ProviderGate = .alwaysAuthorized
  let newEpisodesProvider: NewEpisodesProvider
  let libraryState: LibraryViewState
  let epgService: EPGService
  let collectionsRepository: any CollectionsRepository
  let searchRepository: any SearchRepository
  let catalogRepository: any CatalogRepository
  let filterOptions: any FilterOptionsProviding
  let recentsRepository: any RecentSearchRepository
  let localProgressStore: LocalWatchProgressStore
  let authState: AuthState
  let errorHandler: ErrorHandler
  let clock: AppClock
  let homeSettings: HomeBrowseSettings

  @MainActor func makeSearchModel() -> SearchModel {
    SearchModel(
      repository: searchRepository,
      recentsRepository: recentsRepository,
      errorHandler: errorHandler)
  }

  @MainActor func makeHomeModel() -> HomeModel {
    HomeModel(
      homeFeedRepository: homeFeedRepository,
      authState: authState,
      errorHandler: errorHandler,
      settings: homeSettings,
      homeCache: homeCache)
  }

  @MainActor
  func makeCatalog(kind: MediaKind? = .movie, filter: MediaQuery? = nil) -> MediaCatalog {
    MediaCatalog(
      catalogRepository: catalogRepository,
      searchRepository: searchRepository,
      authState: authState,
      errorHandler: errorHandler,
      clock: clock,
      kind: filter?.kind ?? kind,
      filter: filter)
  }

  @MainActor
  func makeFilterModel(kind: MediaKind = .movie, initialFilter: MediaQuery? = nil) -> FilterModel {
    FilterModel(
      kind: kind,
      options: filterOptions,
      initialFilter: initialFilter)
  }

  @MainActor func makeSportModel() -> SportModel {
    SportModel(
      itemsService: contentService,
      epgService: epgService,
      authState: authState,
      errorHandler: errorHandler,
      clock: clock)
  }

  @MainActor func makeCollectionsModel(previewLimit: Int? = nil) -> CollectionsModel {
    CollectionsModel(
      repository: collectionsRepository,
      authState: authState,
      errorHandler: errorHandler,
      previewLimit: previewLimit)
  }

  @MainActor func makeCollectionDetailModel(_ collection: CuratedCollection) -> CollectionDetailModel {
    CollectionDetailModel(
      collection: collection,
      repository: collectionsRepository,
      errorHandler: errorHandler)
  }

  @MainActor func makeWatchingModel(tab: WatchingTab) -> WatchingModel {
    WatchingModel(
      watchingRepository: watchingRepository,
      libraryState: libraryState,
      authState: authState,
      errorHandler: errorHandler,
      tab: tab,
      newEpisodesProvider: newEpisodesProvider,
      secondaryNewEpisodes: { [secondaryWatching, providerGate] in
        guard let secondaryWatching,
              await providerGate.isAuthorized(.anime365)
        else { return [] }
        return try await secondaryWatching.newEpisodes()
      })
  }
}

struct LibraryFeatureFactory {
  let contentService: VideoContentService
  let actionsService: UserActionsService
  let historyRepository: any HistoryRepository
  let bookmarkItemsRepository: any BookmarkFolderItemsRepository
  let localProgressStore: LocalWatchProgressStore
  let libraryState: LibraryViewState
  /// Last-known bookmark folder contents; owned by the composition root (cleared on logout).
  let bookmarkPageCache: BookmarkPageCache
  let authState: AuthState
  let errorHandler: ErrorHandler

  @MainActor func makeBookmarksCatalog() -> BookmarksCatalog {
    BookmarksCatalog(
      bookmarkItemsRepository: bookmarkItemsRepository,
      libraryState: libraryState,
      authState: authState,
      errorHandler: errorHandler)
  }

  @MainActor func makeBookmarkModel(_ folder: LibraryFolder) -> BookmarkModel {
    BookmarkModel(
      folder: folder,
      bookmarkItemsRepository: bookmarkItemsRepository,
      libraryState: libraryState,
      errorHandler: errorHandler,
      pageCache: bookmarkPageCache)
  }

  @MainActor func makeHistoryModel() -> HistoryModel {
    HistoryModel(
      repository: historyRepository,
      localProgressStore: localProgressStore,
      authState: authState,
      errorHandler: errorHandler)
  }

  @MainActor func makeBookmarkActionModel(item: MediaSummary) -> BookmarkActionModel {
    BookmarkActionModel(
      item: item,
      membershipProvider: KinoPubLibraryAdapter(actionsService: actionsService),
      libraryState: libraryState,
      errorHandler: errorHandler)
  }
}

/// Resolved destination for a provider-qualified media route. The provider-specific mapping is
/// decided once, in the feature factory; screens render a typed result instead of branching.
@MainActor
enum MediaDetailRoute {
  case legacy(MediaItemModel)
  case unavailable(ContentID)
}

struct MediaFeatureFactory {
  let contentService: VideoContentService
  let searchRepository: any SearchRepository
  let kinoSearchAdapter: any SearchRepository
  let mediaDetailsRepository: any MediaDetailsRepository
  /// Anime365 catalog (details + favorites); nil for previews without the provider.
  let anime365Catalog: Anime365CatalogAdapter?
  /// Anime365 animelist status sync; nil for previews without the provider.
  let anime365Animelist: Anime365AnimelistRepository?
  /// Anime365 playback resolver; nil for previews without the provider.
  let anime365Playback: Anime365PlaybackAdapter?
  /// Anime365 watching feeds (also exposes the franchise watch order); nil for previews.
  let anime365Watching: Anime365WatchingRepository?
  /// Anime365 recommendations; nil for previews without the provider.
  let anime365Recommendations: Anime365RecommendationAdapter?
  /// IMDb trailer fallback for Anime365 (no own trailers); nil for previews without it.
  let imdbTrailerProvider: (any TrailerProviding)?

  /// The domain franchise provider (anime365 chain → neutral seasons); nil when the provider is
  /// not configured. The gate lives inside the adapter: only anime365 content resolves a chain.
  private var anime365Franchise: (any FranchiseProviding)? {
    guard let anime365Catalog, let anime365Watching else { return nil }
    return Anime365FranchiseAdapter(watching: anime365Watching, catalog: anime365Catalog)
  }
  let actionsService: UserActionsService
  let downloadManager: DownloadManager<DownloadMeta>
  let downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>
  let localProgressStore: LocalWatchProgressStore
  let seasonDownloadManager: SeasonDownloadManager
  let libraryState: LibraryViewState
  let commentsRepository: any CommentsRepository
  let extrasService: any MediaExtrasProviding
  let reviewsProvider: any ReviewsProviding
  let imagesProvider: any IMDbImagesProviding
  let episodesProvider: any IMDbEpisodesProviding
  let creditsProvider: any IMDbCreditsProviding
  let imdbSearchProvider: any IMDbSearchProviding
  let episodeRatingsService: any EpisodeRatingsService
  let preferences: any UserPreferences
  let fileMetadata: any FileMetadataReading
  let playbackActivity: any PlaybackActivityCoordinating
  let makeRemoteCommands: @MainActor () -> any PlayerRemoteCommandManaging
  let makeNotificationCenter: () -> NotificationCenter
  let errorHandler: ErrorHandler

  /// Last-known detail screen state; owned by the composition root (cleared on logout).
  let mediaDetailCache: MediaDetailCache

  /// kino.pub recommendation semantics (genre + director/cast filters).
  private nonisolated var kinoRecommendationAdapter: KinoPubRecommendationAdapter {
    KinoPubRecommendationAdapter(search: kinoSearchAdapter)
  }

  @MainActor func makeMediaItemModel(id: Int) -> MediaItemModel {
    MediaItemModel(
      mediaItemId: id,
      detailsLoader: kinoDetailsLoader,
      detailCache: mediaDetailCache,
      recommendationsRepository: kinoRecommendationAdapter,
      downloadManager: downloadManager,
      linkProvider: RouteLinkProvider(),
      errorHandler: errorHandler,
      libraryState: libraryState,
      localProgressStore: localProgressStore,
      seasonDownloadManager: seasonDownloadManager,
      episodeRatingsService: episodeRatingsService,
      extrasService: extrasService,
      reviewsProvider: reviewsProvider,
      preferences: preferences)
  }

  @MainActor func makeMediaDetailsModel(contentID: ContentID) -> MediaDetailsModel {
    MediaDetailsModel(
      contentID: contentID,
      repository: mediaDetailsRepository,
      errorHandler: errorHandler)
  }

  /// kino.pub details loader: transport fetch + domain mapping.
  private nonisolated var kinoDetailsLoader: @Sendable (ContentID) async throws -> MediaDetails {
    { contentID in
      guard let id = contentID.integerValue else { throw MediaError.invalidContent(contentID) }
      let item = try await contentService.fetchDetails(for: "\(id)").item
      return KinoPubMediaMapper.mapDetails(item) ?? MediaDetails.placeholder(contentID: contentID)
    }
  }

  /// Anime365 details loader: the provider catalog adapter.
  @MainActor func makeAnime365MediaItemModel(contentID: ContentID) -> MediaItemModel {
    let catalog = anime365Catalog
    return MediaItemModel(
      mediaItemId: contentID.integerValue ?? 0,
      contentID: contentID,
      detailsLoader: { contentID in
        guard let catalog else { throw MediaError.invalidContent(contentID) }
        return try await catalog.mediaDetails(contentID: contentID)
      },
      watchStateSyncer: { [animelist = anime365Animelist] contentID, watched, episodesWatched, total in
        guard contentID.provider == .anime365,
              let seriesID = contentID.integerValue,
              let animelist
        else { return }
        let status: Anime365AnimelistStatus?
        if let episodesWatched {
          // Series: the site tracks "N / total"; all watched implies completed.
          let total = total ?? 0
          status = total > 0 && episodesWatched >= total ? .completed : .watching
        } else {
          status = watched ? .completed : nil
        }
        try? await animelist.setStatus(
          seriesID: seriesID, status: status, episodesWatched: episodesWatched)
      },
      trailerProvider: imdbTrailerProvider,
      imdbSearchProvider: imdbSearchProvider,
      trailerResolver: { contentID, episodeID in
        guard let playback = anime365Playback else { return nil }
        return try? await playback.playbackSource(
          for: contentID, episode: episodeID, translation: nil).url
      },
      franchiseProvider: anime365Franchise,
      franchiseSeasonRouteProvider: { contentID in
        Route.content(contentID) as any Hashable
      },
      detailCache: mediaDetailCache,
      downloadFileProvider: { [playback = anime365Playback] contentID, episode in
        guard let playback else { return [] }
        return try await playback.downloadOptions(for: contentID, episode: episode)
      },
      showsWatchlistForAnyKind: true,
      recommendationsRepository: anime365Recommendations ?? kinoRecommendationAdapter,
      downloadManager: downloadManager,
      linkProvider: RouteLinkProvider(),
      errorHandler: errorHandler,
      libraryState: libraryState,
      localProgressStore: localProgressStore,
      seasonDownloadManager: seasonDownloadManager,
      episodeRatingsService: episodeRatingsService,
      extrasService: extrasService,
      reviewsProvider: reviewsProvider,
      imagesProvider: imagesProvider,
      episodesProvider: episodesProvider,
      creditsProvider: creditsProvider,
      preferences: preferences)
  }

  /// Provider-neutral route resolution for a qualified content id. Provider dispatch happens in the
  /// composition layer; navigation and presentation never branch on concrete providers.
  @MainActor
  func makeMediaDetailRoute(for contentID: ContentID) -> MediaDetailRoute {
    switch contentID.provider {
    case .kinoPub:
      if let numericID = contentID.integerValue {
        return .legacy(makeMediaItemModel(id: numericID))
      }
      return .unavailable(contentID)
    case .anime365:
      return .legacy(makeAnime365MediaItemModel(contentID: contentID))
    default:
      return .unavailable(contentID)
    }
  }

  @MainActor func makeCommentsStore(mediaID: Int) -> CommentsStore {
    CommentsStore(mediaID: mediaID, repository: commentsRepository)
  }


  @MainActor
  func makePlayerManager(
    item: PlaybackItem,
    mode: WatchMode,
    episodeQueue: [PlaybackItem] = []
  ) -> PlayerManager {
    // Provider dispatch at composition: Anime365 items resolve playback through the provider
    // adapter (no inline files); kino.pub items use the player's remote source repository.
    let playbackRepository: (any PlaybackRepository)? =
      item.contentID.provider == .anime365 ? anime365Playback : nil
    return PlayerManager(
      playItem: item,
      watchMode: mode,
      downloadedFilesDatabase: downloadedFilesDatabase,
      actionsService: actionsService,
      watchProgressSync: WatchProgressSync(actionsService: actionsService, supportedProvider: .kinoPub),
      contentService: contentService,
      localProgressStore: localProgressStore,
      libraryState: libraryState,
      preferences: preferences,
      fileMetadata: fileMetadata,
      playbackActivity: playbackActivity,
      remoteCommands: makeRemoteCommands(),
      notificationCenter: makeNotificationCenter(),
      playbackRepository: playbackRepository,
      episodeQueue: episodeQueue)
  }
}

struct DownloadsFeatureFactory {
  let downloadsDatabase: DownloadedFilesDatabase<DownloadMeta>
  let downloadManager: DownloadManager<DownloadMeta>
  let fileMetadata: any FileMetadataReading
  let fileReveal: FileRevealAction
  let storageUsageService: StorageUsageService

  @MainActor func makeCatalog() -> DownloadsCatalog {
    DownloadsCatalog(
      downloadsDatabase: downloadsDatabase,
      downloadManager: downloadManager,
      fileMetadata: fileMetadata,
      fileReveal: fileReveal)
  }

  @MainActor func makeStorageStore() -> StorageBreakdownStore {
    StorageBreakdownStore(service: storageUsageService)
  }
}

struct ProfileFeatureFactory {
  let deviceService: DeviceService
  let preferences: any UserPreferences
  let lifecycle: ApplicationLifecycleActions
  let authState: AuthState
  let errorHandler: ErrorHandler

  @MainActor func makeProfileModel() -> ProfileModel {
    ProfileModel(authState: authState)
  }

  @MainActor func makePreferencesSettingsModel() -> PreferencesSettingsModel {
    PreferencesSettingsModel(preferences: preferences, lifecycle: lifecycle)
  }

  @MainActor func makeDeviceSettingsModel() -> DeviceSettingsModel {
    DeviceSettingsModel(deviceService: deviceService, errorHandler: errorHandler)
  }

  @MainActor func makeDevicesModel() -> DevicesListModel {
    DevicesListModel(deviceService: deviceService, errorHandler: errorHandler)
  }
}
