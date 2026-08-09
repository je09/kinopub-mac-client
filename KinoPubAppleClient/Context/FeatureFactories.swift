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
  let auth: AuthFeatureFactory
  let browse: BrowseFeatureFactory
  let library: LibraryFeatureFactory
  let media: MediaFeatureFactory
  let downloads: DownloadsFeatureFactory
  let profile: ProfileFeatureFactory
}

struct AuthFeatureFactory {
  private let authService: AuthorizationService
  private let authState: AuthState
  private let errorHandler: ErrorHandler
  private let platform: AuthorizationPlatformServices
  private let pollingClock: AuthorizationPollingClock

  init(
    authService: AuthorizationService,
    authState: AuthState,
    errorHandler: ErrorHandler,
    platform: AuthorizationPlatformServices,
    pollingClock: AuthorizationPollingClock
  ) {
    self.authService = authService
    self.authState = authState
    self.errorHandler = errorHandler
    self.platform = platform
    self.pollingClock = pollingClock
  }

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
  private let contentService: VideoContentService
  private let epgService: EPGService
  private let collectionsService: CollectionsService
  private let searchRepository: any SearchRepository
  private let recentsRepository: any RecentSearchRepository
  private let localProgressStore: LocalWatchProgressStore
  private let authState: AuthState
  private let errorHandler: ErrorHandler
  private let clock: AppClock

  init(
    contentService: VideoContentService,
    epgService: EPGService,
    collectionsService: CollectionsService,
    searchRepository: any SearchRepository,
    recentsRepository: any RecentSearchRepository,
    localProgressStore: LocalWatchProgressStore,
    authState: AuthState,
    errorHandler: ErrorHandler,
    clock: AppClock
  ) {
    self.contentService = contentService
    self.epgService = epgService
    self.collectionsService = collectionsService
    self.searchRepository = searchRepository
    self.recentsRepository = recentsRepository
    self.localProgressStore = localProgressStore
    self.authState = authState
    self.errorHandler = errorHandler
    self.clock = clock
  }

  @MainActor func makeSearchModel() -> SearchModel {
    SearchModel(
      repository: searchRepository,
      recentsRepository: recentsRepository,
      errorHandler: errorHandler)
  }

  @MainActor func makeHomeModel() -> HomeModel {
    HomeModel(
      itemsService: contentService,
      localProgressStore: localProgressStore,
      authState: authState,
      errorHandler: errorHandler,
      clock: clock)
  }

  @MainActor
  func makeCatalog(
    contentType: MediaType = .movie,
    shortcut: MediaShortcut = .hot,
    filter: MediaItemsFilter? = nil
  ) -> MediaCatalog {
    MediaCatalog(
      itemsService: contentService,
      authState: authState,
      errorHandler: errorHandler,
      clock: clock,
      contentType: contentType,
      shortcut: shortcut,
      filter: filter)
  }

  @MainActor
  func makeFilterModel(contentType: MediaType, initialFilter: MediaItemsFilter?) -> FilterModel {
    FilterModel(
      contentType: contentType,
      filterDataService: contentService,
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

  @MainActor func makeCollectionsModel() -> CollectionsModel {
    CollectionsModel(
      collectionsService: collectionsService,
      authState: authState,
      errorHandler: errorHandler)
  }

  @MainActor func makeCollectionDetailModel(_ collection: Collection) -> CollectionDetailModel {
    CollectionDetailModel(
      collection: collection,
      collectionsService: collectionsService,
      errorHandler: errorHandler)
  }

  @MainActor func makeWatchingModel(tab: WatchingTab) -> WatchingModel {
    WatchingModel(
      itemsService: contentService,
      authState: authState,
      errorHandler: errorHandler,
      tab: tab)
  }
}

struct LibraryFeatureFactory {
  private let contentService: VideoContentService
  private let actionsService: UserActionsService
  private let localProgressStore: LocalWatchProgressStore
  private let libraryState: MediaLibraryStore
  private let authState: AuthState
  private let errorHandler: ErrorHandler

  init(
    contentService: VideoContentService,
    actionsService: UserActionsService,
    localProgressStore: LocalWatchProgressStore,
    libraryState: MediaLibraryStore,
    authState: AuthState,
    errorHandler: ErrorHandler
  ) {
    self.contentService = contentService
    self.actionsService = actionsService
    self.localProgressStore = localProgressStore
    self.libraryState = libraryState
    self.authState = authState
    self.errorHandler = errorHandler
  }

  @MainActor func makeBookmarksCatalog() -> BookmarksCatalog {
    BookmarksCatalog(
      itemsService: contentService,
      libraryState: libraryState,
      authState: authState,
      errorHandler: errorHandler)
  }

  @MainActor func makeBookmarkModel(_ bookmark: Bookmark) -> BookmarkModel {
    BookmarkModel(
      bookmark: bookmark,
      itemsService: contentService,
      actionsService: actionsService,
      libraryState: libraryState,
      errorHandler: errorHandler)
  }

  @MainActor func makeHistoryModel() -> HistoryModel {
    HistoryModel(
      itemsService: contentService,
      actionsService: actionsService,
      localProgressStore: localProgressStore,
      authState: authState,
      errorHandler: errorHandler)
  }

  @MainActor func makeBookmarkActionModel(item: MediaSummary) -> BookmarkActionModel {
    BookmarkActionModel(
      item: item,
      actionsService: actionsService,
      libraryState: libraryState,
      errorHandler: errorHandler)
  }
}

struct MediaFeatureFactory {
  private let contentService: VideoContentService
  private let actionsService: UserActionsService
  private let downloadManager: DownloadManager<DownloadMeta>
  private let downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>
  private let localProgressStore: LocalWatchProgressStore
  private let seasonDownloadManager: SeasonDownloadManager
  private let libraryState: MediaLibraryStore
  private let commentsRepository: any CommentsRepository
  private let extrasService: any MediaExtrasProviding
  private let preferences: any UserPreferences
  private let fileMetadata: any FileMetadataReading
  private let playbackActivity: any PlaybackActivityCoordinating
  private let makeRemoteCommands: @MainActor () -> any PlayerRemoteCommandManaging
  private let makeNotificationCenter: () -> NotificationCenter
  private let errorHandler: ErrorHandler

  init(
    contentService: VideoContentService,
    actionsService: UserActionsService,
    downloadManager: DownloadManager<DownloadMeta>,
    downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>,
    localProgressStore: LocalWatchProgressStore,
    seasonDownloadManager: SeasonDownloadManager,
    libraryState: MediaLibraryStore,
    commentsRepository: any CommentsRepository,
    extrasService: any MediaExtrasProviding,
    preferences: any UserPreferences,
    fileMetadata: any FileMetadataReading,
    playbackActivity: any PlaybackActivityCoordinating,
    makeRemoteCommands: @escaping @MainActor () -> any PlayerRemoteCommandManaging,
    makeNotificationCenter: @escaping () -> NotificationCenter,
    errorHandler: ErrorHandler
  ) {
    self.contentService = contentService
    self.actionsService = actionsService
    self.downloadManager = downloadManager
    self.downloadedFilesDatabase = downloadedFilesDatabase
    self.localProgressStore = localProgressStore
    self.seasonDownloadManager = seasonDownloadManager
    self.libraryState = libraryState
    self.commentsRepository = commentsRepository
    self.extrasService = extrasService
    self.preferences = preferences
    self.fileMetadata = fileMetadata
    self.playbackActivity = playbackActivity
    self.makeRemoteCommands = makeRemoteCommands
    self.makeNotificationCenter = makeNotificationCenter
    self.errorHandler = errorHandler
  }

  @MainActor func makeMediaItemModel(id: Int) -> MediaItemModel {
    MediaItemModel(
      mediaItemId: id,
      itemsService: contentService,
      downloadManager: downloadManager,
      linkProvider: RouteLinkProvider(),
      errorHandler: errorHandler,
      actionsService: actionsService,
      libraryState: libraryState,
      localProgressStore: localProgressStore,
      seasonDownloadManager: seasonDownloadManager,
      extrasService: extrasService,
      preferences: preferences)
  }

  @MainActor func makeCommentsStore(mediaID: Int) -> CommentsStore {
    CommentsStore(mediaID: mediaID, repository: commentsRepository)
  }

  @MainActor func makeSeasonModel(_ season: Season) -> SeasonModel {
    SeasonModel(
      season: season,
      linkProvider: RouteLinkProvider(),
      downloadManager: downloadManager)
  }

  @MainActor
  func makePlayerManager(
    item: any PlayableItem,
    mode: WatchMode,
    episodeQueue: [Episode] = []
  ) -> PlayerManager {
    PlayerManager(
      playItem: item,
      watchMode: mode,
      downloadedFilesDatabase: downloadedFilesDatabase,
      actionsService: actionsService,
      contentService: contentService,
      localProgressStore: localProgressStore,
      libraryState: libraryState,
      preferences: preferences,
      fileMetadata: fileMetadata,
      playbackActivity: playbackActivity,
      remoteCommands: makeRemoteCommands(),
      notificationCenter: makeNotificationCenter(),
      episodeQueue: episodeQueue)
  }
}

struct DownloadsFeatureFactory {
  private let downloadsDatabase: DownloadedFilesDatabase<DownloadMeta>
  private let downloadManager: DownloadManager<DownloadMeta>
  private let fileMetadata: any FileMetadataReading
  private let storageUsageService: StorageUsageService

  init(
    downloadsDatabase: DownloadedFilesDatabase<DownloadMeta>,
    downloadManager: DownloadManager<DownloadMeta>,
    fileMetadata: any FileMetadataReading,
    storageUsageService: StorageUsageService
  ) {
    self.downloadsDatabase = downloadsDatabase
    self.downloadManager = downloadManager
    self.fileMetadata = fileMetadata
    self.storageUsageService = storageUsageService
  }

  @MainActor func makeCatalog() -> DownloadsCatalog {
    DownloadsCatalog(
      downloadsDatabase: downloadsDatabase,
      downloadManager: downloadManager,
      fileMetadata: fileMetadata)
  }

  @MainActor func makeStorageStore() -> StorageBreakdownStore {
    StorageBreakdownStore(service: storageUsageService)
  }
}

struct ProfileFeatureFactory {
  private let userService: UserService
  private let deviceService: DeviceService
  private let preferences: any UserPreferences
  private let lifecycle: ApplicationLifecycleActions
  private let authState: AuthState
  private let errorHandler: ErrorHandler

  init(
    userService: UserService,
    deviceService: DeviceService,
    preferences: any UserPreferences,
    lifecycle: ApplicationLifecycleActions,
    authState: AuthState,
    errorHandler: ErrorHandler
  ) {
    self.userService = userService
    self.deviceService = deviceService
    self.preferences = preferences
    self.lifecycle = lifecycle
    self.authState = authState
    self.errorHandler = errorHandler
  }

  @MainActor func makeProfileModel() -> ProfileModel {
    ProfileModel(
      userService: userService,
      errorHandler: errorHandler,
      authState: authState,
      preferences: preferences,
      lifecycle: lifecycle)
  }

  @MainActor func makeDeviceSettingsModel() -> DeviceSettingsModel {
    DeviceSettingsModel(deviceService: deviceService, errorHandler: errorHandler)
  }

  @MainActor func makeDevicesModel() -> DevicesListModel {
    DevicesListModel(deviceService: deviceService, errorHandler: errorHandler)
  }
}
