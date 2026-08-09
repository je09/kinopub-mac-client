//
//  AppDependencies.swift
//  KinoPubAppleClient
//
//  The app composition root. It is created once by `KinoPubAppleClientApp`, never placed in the
//  SwiftUI environment, and never exposed as a singleton. Views receive only `FeatureFactories`
//  plus intentionally shared observable state.
//
//  Dependency lifecycle:
//   - App: this root, shared UI state, preferences, library projection, downloads, and repositories.
//   - Session: authorization/token state and account-scoped caches, cleared or reconciled at logout.
//   - Feature: models/stores returned by a feature factory and owned by a screen `@StateObject`.
//   - Transient view: display values, bindings, and one-shot platform actions.
//

import Foundation
import KinoPubBackend
import KinoPubData
import KinoPubDomain
import KinoPubKit
import KinoPubUI
import UserNotifications

struct AppDependencies {
  let navigationState: NavigationState
  let errorHandler: ErrorHandler
  let authState: AuthState
  let networkMonitor: NetworkMonitor
  let appearanceSettings: AppearanceSettings
  let windowSettings: WindowSettings
  let sectionVisibility: SectionVisibilityStore
  let libraryState: MediaLibraryStore
  let featureFactories: FeatureFactories
  let imageLoader: any KinoImageLoading
  let imageCacheActions: ImageCacheActions
  let remoteVideoPlaybackEnabled: Bool
  let notificationCenter: NotificationCenter

  private let deviceService: DeviceService
  private let downloadNotifications: any DownloadNotifying

  @MainActor
  static func make() -> AppDependencies {
    let configuration = BundleConfiguration()
    let defaults = UserDefaults.standard
    let keychainStorage = KeychainStorageImpl(defaults: defaults)
    let accessTokenService = AccessTokenServiceImpl(storage: keychainStorage)
    let preferences = UserDefaultsPreferences(defaults: defaults)
    let fileMetadata = SystemFileMetadataReader()
    let imageCache = ImageCache.shared
    let imageCacheActions = ImageCacheActions.live(cache: imageCache)
    let notificationCenter = NotificationCenter.default
    let clock = AppClock.continuous

    let fileManager = FileManager.default
    let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? fileManager.temporaryDirectory
    let fileSaver = FileSaver(
      fileManager: fileManager,
      documentsDirectoryURL: documents)
    let downloadedFilesDatabase = DownloadedFilesDatabase<DownloadMeta>(fileSaver: fileSaver)
    let downloadsControlDatabase = DownloadsControlDatabase<DownloadMeta>(fileSaver: fileSaver)
    let downloadManager = DownloadManager<DownloadMeta>(
      fileSaver: fileSaver,
      database: downloadedFilesDatabase,
      controlDatabase: downloadsControlDatabase)
    let downloadNotifications = DownloadNotificationManager(
      center: .current(),
      eventCenter: notificationCenter)
    let seasonDownloadManager = SeasonDownloadManager(
      downloadManager: downloadManager,
      notifications: downloadNotifications)
    connectDownloadCallbacks(
      downloadManager: downloadManager,
      seasonDownloadManager: seasonDownloadManager,
      notifications: downloadNotifications)

    let apiSession = URLSessionImpl(session: URLSession(configuration: .default))
    let credentialRefresher = AccessTokenCredentialRefresher(
      baseURL: configuration.baseURL,
      configuration: configuration,
      accessTokenService: accessTokenService,
      session: apiSession)
    let apiClient = makeAPIClient(
      baseURL: configuration.baseURL,
      accessTokenService: accessTokenService,
      session: apiSession,
      credentialRefresher: credentialRefresher)
    let actionsService = UserActionsServiceImpl(apiClient: apiClient)
    let contentService = VideoContentServiceImpl(apiClient: apiClient)
    let auxiliarySession = URLSession(configuration: .default)
    let epgService = EPGServiceImpl(session: auxiliarySession)
    let collectionsService = CollectionsServiceImpl(apiClient: apiClient)
    let deviceService = DeviceServiceImpl(apiClient: apiClient)
    let userService = UserServiceImpl(apiClient: apiClient)
    let authService = AuthorizationServiceImpl(
      apiClient: apiClient,
      configuration: configuration,
      accessTokenService: accessTokenService,
      credentialRefresher: credentialRefresher)

    let localProgressStore = LocalWatchProgressStore(
      fileURL: documents.appendingPathComponent("local_watch_progress.json"))
    let libraryState = MediaLibraryStore(
      downloadManager: downloadManager,
      downloadedFilesDatabase: downloadedFilesDatabase,
      progressStore: localProgressStore,
      actionsService: actionsService,
      persistence: .file(documents.appendingPathComponent("media_library.json")),
      fileMetadata: fileMetadata)

    let navigationState = NavigationState()
    let errorHandler = ErrorHandler()
    let authState = AuthState(
      authService: authService,
      accessTokenService: accessTokenService,
      deviceService: deviceService)
    let networkMonitor = NetworkMonitor(isOnline: true, startMonitoring: true)
    let settingsPersistence = UserDefaultsAppearanceSettingsPersistence(defaults: defaults)
    let appearanceSettings = AppearanceSettings(persistence: settingsPersistence)
    let windowSettings = WindowSettings(
      persistence: settingsPersistence,
      windowLevel: .live)
    let sectionVisibility = SectionVisibilityStore(
      persistence: UserDefaultsSectionVisibilityPersistence(defaults: defaults))

    let storageService = makeStorageUsageService(
      database: downloadedFilesDatabase,
      fileMetadata: fileMetadata,
      imageCache: imageCacheActions,
      epgService: epgService)
    let featureFactories = makeFeatureFactories(
      authService: authService,
      contentService: contentService,
      epgService: epgService,
      collectionsService: collectionsService,
      deviceService: deviceService,
      userService: userService,
      actionsService: actionsService,
      searchRepository: SearchRepositoryAdapter(client: apiClient),
      recentsRepository: UserDefaultsRecentSearchRepository(defaults: defaults),
      commentsRepository: CommentsRepositoryAdapter(client: apiClient),
      extrasService: KinopoiskExtrasService(session: auxiliarySession),
      downloadedFilesDatabase: downloadedFilesDatabase,
      downloadManager: downloadManager,
      seasonDownloadManager: seasonDownloadManager,
      localProgressStore: localProgressStore,
      libraryState: libraryState,
      preferences: preferences,
      fileMetadata: fileMetadata,
      storageService: storageService,
      authState: authState,
      errorHandler: errorHandler,
      clock: clock,
      authorizationPollingClock: .continuous,
      authorizationPlatform: .live,
      lifecycle: .live,
      playbackActivity: LivePlaybackActivityCoordinator(),
      makeRemoteCommands: { SystemPlayerRemoteCommands(commands: .shared()) },
      makeNotificationCenter: { notificationCenter })

    return AppDependencies(
      navigationState: navigationState,
      errorHandler: errorHandler,
      authState: authState,
      networkMonitor: networkMonitor,
      appearanceSettings: appearanceSettings,
      windowSettings: windowSettings,
      sectionVisibility: sectionVisibility,
      libraryState: libraryState,
      featureFactories: featureFactories,
      imageLoader: imageCache,
      imageCacheActions: imageCacheActions,
      remoteVideoPlaybackEnabled: true,
      notificationCenter: notificationCenter,
      deviceService: deviceService,
      downloadNotifications: downloadNotifications)
  }

  /// Fully isolated fixture graph: in-memory persistence, no-op platform adapters, disabled path
  /// monitoring/notifications, blocked downloads, mock repositories, and a fixed clock.
  @MainActor
  static func preview() -> AppDependencies {
    let accessTokenService = AccessTokenServiceMock()
    let preferences = InMemoryUserPreferences()
    let fileMetadata = InMemoryFileMetadataReader()
    let notificationCenter = NotificationCenter()
    let clock = AppClock.fixed(Date(timeIntervalSince1970: 1_700_000_000))

    let fileSaver = InMemoryFileSaver()
    let downloadedFilesDatabase = DownloadedFilesDatabase<DownloadMeta>(
      inMemoryFiles: [],
      fileLocation: fileSaver)
    let sessionConfiguration = URLSessionConfiguration.ephemeral
    sessionConfiguration.urlCache = nil
    sessionConfiguration.protocolClasses = [PreviewBlockingURLProtocol.self]
    let downloadManager = DownloadManager<DownloadMeta>(
      fileSaver: fileSaver,
      database: downloadedFilesDatabase,
      sessionConfiguration: sessionConfiguration)
    let downloadNotifications = NoopDownloadNotifications()
    let seasonDownloadManager = SeasonDownloadManager(
      downloadManager: downloadManager,
      notifications: downloadNotifications)
    connectDownloadCallbacks(
      downloadManager: downloadManager,
      seasonDownloadManager: seasonDownloadManager,
      notifications: downloadNotifications)

    let actionsService = UserActionsServiceMock()
    let contentService = VideoContentServiceMock()
    let epgService = EPGServiceMock()
    let collectionsService = CollectionsServiceMock()
    let deviceService = DeviceServiceMock()
    let userService = UserServiceMock()
    let authService = AuthorizationServiceMock()
    let localProgressStore = LocalWatchProgressStore(inMemoryWith: clock.now)
    let libraryState = MediaLibraryStore(
      downloadManager: downloadManager,
      downloadedFilesDatabase: downloadedFilesDatabase,
      progressStore: localProgressStore,
      actionsService: actionsService,
      persistence: .memory,
      fileMetadata: fileMetadata)

    let navigationState = NavigationState()
    let errorHandler = ErrorHandler()
    let authState = AuthState(
      authService: authService,
      accessTokenService: accessTokenService,
      deviceService: deviceService)
    let networkMonitor = NetworkMonitor(isOnline: true, startMonitoring: false)
    let settingsPersistence = InMemoryAppearanceSettingsPersistence()
    let appearanceSettings = AppearanceSettings(persistence: settingsPersistence)
    let windowSettings = WindowSettings(
      persistence: settingsPersistence,
      windowLevel: .disabled)
    let sectionVisibility = SectionVisibilityStore(
      persistence: InMemorySectionVisibilityPersistence())

    let featureFactories = makeFeatureFactories(
      authService: authService,
      contentService: contentService,
      epgService: epgService,
      collectionsService: collectionsService,
      deviceService: deviceService,
      userService: userService,
      actionsService: actionsService,
      searchRepository: SearchRepositoryStub(),
      recentsRepository: InMemoryRecentSearchRepository(),
      commentsRepository: PreviewCommentsRepository(),
      extrasService: EmptyMediaExtrasService(),
      downloadedFilesDatabase: downloadedFilesDatabase,
      downloadManager: downloadManager,
      seasonDownloadManager: seasonDownloadManager,
      localProgressStore: localProgressStore,
      libraryState: libraryState,
      preferences: preferences,
      fileMetadata: fileMetadata,
      storageService: .inMemory,
      authState: authState,
      errorHandler: errorHandler,
      clock: clock,
      authorizationPollingClock: .disabled(at: clock.now()),
      authorizationPlatform: .disabled,
      lifecycle: .disabled,
      playbackActivity: NoopPlaybackActivityCoordinator(),
      makeRemoteCommands: { NoopPlayerRemoteCommands() },
      makeNotificationCenter: { notificationCenter })

    return AppDependencies(
      navigationState: navigationState,
      errorHandler: errorHandler,
      authState: authState,
      networkMonitor: networkMonitor,
      appearanceSettings: appearanceSettings,
      windowSettings: windowSettings,
      sectionVisibility: sectionVisibility,
      libraryState: libraryState,
      featureFactories: featureFactories,
      imageLoader: DisabledImageLoader(),
      imageCacheActions: .disabled,
      remoteVideoPlaybackEnabled: false,
      notificationCenter: notificationCenter,
      deviceService: deviceService,
      downloadNotifications: downloadNotifications)
  }

  func registerAuthorizedDevice() async {
    await deviceService.registerDeviceName()
    await deviceService.syncCapabilities()
  }

  @MainActor
  func requestDownloadNotificationPermission() async {
    _ = await downloadNotifications.requestPermission()
  }

  // MARK: - Composition helpers

  @MainActor
  private static func makeFeatureFactories(
    authService: AuthorizationService,
    contentService: VideoContentService,
    epgService: EPGService,
    collectionsService: CollectionsService,
    deviceService: DeviceService,
    userService: UserService,
    actionsService: UserActionsService,
    searchRepository: any SearchRepository,
    recentsRepository: any RecentSearchRepository,
    commentsRepository: any CommentsRepository,
    extrasService: any MediaExtrasProviding,
    downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>,
    downloadManager: DownloadManager<DownloadMeta>,
    seasonDownloadManager: SeasonDownloadManager,
    localProgressStore: LocalWatchProgressStore,
    libraryState: MediaLibraryStore,
    preferences: any UserPreferences,
    fileMetadata: any FileMetadataReading,
    storageService: StorageUsageService,
    authState: AuthState,
    errorHandler: ErrorHandler,
    clock: AppClock,
    authorizationPollingClock: AuthorizationPollingClock,
    authorizationPlatform: AuthorizationPlatformServices,
    lifecycle: ApplicationLifecycleActions,
    playbackActivity: any PlaybackActivityCoordinating,
    makeRemoteCommands: @escaping @MainActor () -> any PlayerRemoteCommandManaging,
    makeNotificationCenter: @escaping () -> NotificationCenter
  ) -> FeatureFactories {
    FeatureFactories(
      auth: AuthFeatureFactory(
        authService: authService,
        authState: authState,
        errorHandler: errorHandler,
        platform: authorizationPlatform,
        pollingClock: authorizationPollingClock),
      browse: BrowseFeatureFactory(
        contentService: contentService,
        epgService: epgService,
        collectionsService: collectionsService,
        searchRepository: searchRepository,
        recentsRepository: recentsRepository,
        localProgressStore: localProgressStore,
        authState: authState,
        errorHandler: errorHandler,
        clock: clock),
      library: LibraryFeatureFactory(
        contentService: contentService,
        actionsService: actionsService,
        localProgressStore: localProgressStore,
        libraryState: libraryState,
        authState: authState,
        errorHandler: errorHandler),
      media: MediaFeatureFactory(
        contentService: contentService,
        actionsService: actionsService,
        downloadManager: downloadManager,
        downloadedFilesDatabase: downloadedFilesDatabase,
        localProgressStore: localProgressStore,
        seasonDownloadManager: seasonDownloadManager,
        libraryState: libraryState,
        commentsRepository: commentsRepository,
        extrasService: extrasService,
        preferences: preferences,
        fileMetadata: fileMetadata,
        playbackActivity: playbackActivity,
        makeRemoteCommands: makeRemoteCommands,
        makeNotificationCenter: makeNotificationCenter,
        errorHandler: errorHandler),
      downloads: DownloadsFeatureFactory(
        downloadsDatabase: downloadedFilesDatabase,
        downloadManager: downloadManager,
        fileMetadata: fileMetadata,
        storageUsageService: storageService),
      profile: ProfileFeatureFactory(
        userService: userService,
        deviceService: deviceService,
        preferences: preferences,
        lifecycle: lifecycle,
        authState: authState,
        errorHandler: errorHandler))
  }

  @MainActor
  private static func connectDownloadCallbacks(
    downloadManager: DownloadManager<DownloadMeta>,
    seasonDownloadManager: SeasonDownloadManager,
    notifications: any DownloadNotifying
  ) {
    downloadManager.onDownloadFinished = { [weak seasonDownloadManager, weak notifications] url, meta in
      Task { @MainActor in
        let handledBySeason = seasonDownloadManager?.handleFinished(url: url) ?? false
        if !handledBySeason {
          notifications?.notifyFinished(title: meta.notificationTitle, identifier: "\(meta.id)")
        }
      }
    }
    downloadManager.onDownloadFailed = { [weak notifications] _, meta, _ in
      Task { @MainActor in
        notifications?.notifyFailed(title: meta.notificationTitle, identifier: "\(meta.id)")
      }
    }
  }

  private static func makeAPIClient(
    baseURL: String,
    accessTokenService: AccessTokenService,
    session: URLSessionProtocol,
    credentialRefresher: any CredentialRefreshing
  ) -> APIClient {
    APIClient(
      baseUrl: baseURL,
      plugins: [AccessTokenPlugin(accessTokenService: accessTokenService)],
      session: session,
      cache: ResponseCache(),
      credentialRefresher: credentialRefresher,
      cachePartitionProvider: AccessTokenCachePartitionProvider(
        accessTokenService: accessTokenService))
  }

  private static func makeStorageUsageService(
    database: DownloadedFilesDatabase<DownloadMeta>,
    fileMetadata: any FileMetadataReading,
    imageCache: ImageCacheActions,
    epgService: EPGService
  ) -> StorageUsageService {
    StorageUsageService(
      load: {
        let downloadURLs = (database.readData() ?? []).map { database.localFileURL(for: $0) }
        return await Task.detached(priority: .utility) {
          let total = fileMetadata.appStorageRoots().reduce(Int64(0)) {
            $0 + fileMetadata.byteSize(of: $1)
          }
          let downloads = downloadURLs.reduce(Int64(0)) {
            $0 + fileMetadata.byteSize(of: $1)
          }
          return StorageUsage(
            total: total,
            downloads: downloads,
            imageCache: Int64(imageCache.diskUsageBytes()),
            epg: EPGServiceImpl.diskUsageBytes())
        }.value
      },
      clearImageCache: {
        await Task.detached(priority: .utility) {
          let bytes = Int64(imageCache.diskUsageBytes())
          imageCache.clear()
          return bytes
        }.value
      },
      clearEPGCache: {
        let bytes = await Task.detached(priority: .utility) {
          EPGServiceImpl.diskUsageBytes()
        }.value
        await epgService.clearCache()
        return bytes
      })
  }
}

private struct PreviewCommentsRepository: CommentsRepository {
  func comments(for mediaID: Int) async throws -> [KinoPubDomain.Comment] { [] }
}
