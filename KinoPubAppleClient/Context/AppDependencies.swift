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

import AppKit
import Foundation
import CryptoKit
import Anime365Data
import KinoPubBackend
import KinoPubData
import KinoPubDomain
import KinoPubKit
import KinoPubImagePipeline
import KinoPubUI
import UserNotifications

struct AppDependencies {
  let navigationState: NavigationState
  let errorHandler: ErrorHandler
  let authState: AuthState
  let networkMonitor: NetworkMonitor
  let appearanceSettings: AppearanceSettings
  let homeBrowseSettings: HomeBrowseSettings
  let windowSettings: WindowSettings
  let sectionVisibility: SectionVisibilityStore
  let playerWindowCoordinator: PlayerWindowCoordinator
  let libraryState: LibraryViewState
  let accountProfile: AccountProfileState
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
    let animeConfig = Anime365Config(defaults: defaults)
    let anime365Provider = Anime365Provider(
      session: URLSession.shared,
      storage: keychainStorage,
      appIDProvider: { animeConfig.appID() })
    let providerSessionStore = ProviderSessionStore(
      authenticators: [.anime365: anime365Provider.authentication])
    let preferences = UserDefaultsPreferences(defaults: defaults)
    let providerPreferenceStore = ProviderPreferenceStore(defaults: defaults)
    let homeBrowseSettings = HomeBrowseSettings(defaults: defaults)
    let fileMetadata = SystemFileMetadataReader()
    let imageCache = ImageCache.shared
    let imageCacheActions = ImageCacheActions.live(cache: imageCache)
    let notificationCenter = NotificationCenter.default
    let clock = AppClock.continuous

    let fileManager = FileManager.default
    let documents =
      fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
      ?? fileManager.temporaryDirectory
    let fileSaver = FileSaver(
      fileManager: fileManager,
      documentsDirectoryURL: documents)
    let downloadedFilesDatabase = DownloadedFilesDatabase<DownloadMeta>(fileSaver: fileSaver)
    let downloadNotifications = DownloadNotificationManager(
      center: .current(),
      eventCenter: notificationCenter)
    let (downloadManager, seasonDownloadManager) = makeDownloadStack(
      fileSaver: fileSaver,
      database: downloadedFilesDatabase,
      controlDatabase: DownloadsControlDatabase<DownloadMeta>(fileSaver: fileSaver),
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
    let kinoSearchAdapter = SearchRepositoryAdapter(client: apiClient)
    // Provider-dispatched summary resolution for local-first screens (bookmarks + history): a
    // kino.pub id resolves through its transport item, anything else (anime365) through the
    // provider catalog.
    // A signed-out secondary provider contributes nothing anywhere (ADR-0003 §5): the gate is read
    // per call, so connecting Anime365 in Settings lights it up without a relaunch.
    let providerGate = ProviderGate.live(providerSessionStore)
    let resolveSummaryForLocalFirst: @Sendable (ContentID) async -> MediaSummary? = {
      [catalog = anime365Provider.catalog] contentID in
      switch contentID.provider {
      case .kinoPub:
        guard let id = contentID.integerValue,
              let item = try? await contentService.fetchDetails(for: "\(id)").item
        else { return nil }
        return MediaSummaryMapper.map(item)
      default:
        // Single choke point for the local-first screens: refusing to resolve a summary drops the
        // provider's stored history and bookmark entries from the lists (the local data itself is
        // kept on disk and returns when the provider is connected again).
        guard await providerGate.isAuthorized(contentID.provider),
              let details = try? await catalog.mediaDetails(contentID: contentID)
        else { return nil }
        return MediaSummaryProjection.summary(from: details)
      }
    }
    let aggregatingSearchRepository = AggregatingSearchRepository(
      providers: [
        kinoSearchAdapter,
        GatedSearchRepository(
          wrapping: Anime365SearchRepository(catalog: anime365Provider.catalog),
          providerID: .anime365,
          gate: providerGate),
      ],
      currentRanking: { [providerPreferenceStore] in providerPreferenceStore.ranking },
      franchise: GatedFranchiseProvider(
        wrapping: Anime365FranchiseAdapter(
          watching: anime365Provider.watching,
          catalog: anime365Provider.catalog),
        providerID: .anime365,
        gate: providerGate))
    let auxiliarySession = URLSession(configuration: .default)
    let mediaSession = URLSession(configuration: .default)
    let epgService = EPGServiceImpl(session: auxiliarySession)
    let collectionsRepository = CollectionsRepositoryAdapter(client: apiClient)
    let deviceService = DeviceServiceImpl(apiClient: apiClient)
    let userService = UserServiceImpl(apiClient: apiClient)
    let authService = AuthorizationServiceImpl(
      apiClient: apiClient,
      configuration: configuration,
      accessTokenService: accessTokenService,
      credentialRefresher: credentialRefresher)

    let localProgressStore = LocalWatchProgressStore(
      fileURL: documents.appendingPathComponent("local_watch_progress.json"))
    let libraryAdapter = KinoPubLibraryAdapter(actionsService: actionsService)
    let libraryRepository = LibraryRepository(
      synchronizer: libraryAdapter,
      persistenceFileURL: documents.appendingPathComponent("media_library.json"))
    let libraryState = LibraryViewState(
      repository: libraryRepository,
      folderSession: libraryAdapter,
      downloadManager: downloadManager,
      downloadedFilesDatabase: downloadedFilesDatabase,
      fileMetadata: fileMetadata)

    let navigationState = NavigationState()
    let errorHandler = ErrorHandler()
    let accountProfile = AccountProfileState(userService: userService, errorHandler: errorHandler)
    let accountKeyDefaultsKey = "library.accountPartitionKey"
    let accountKeyProvider = { () async -> String? in
      // Keep a resolved identity stable across refresh-token rotation and offline launches. Logout
      // removes it before another account can activate on this installation.
      if let cached = defaults.string(forKey: accountKeyDefaultsKey), !cached.isEmpty {
        return cached
      }
      guard let user = try? await userService.fetchUserData() else {
        // Offline fallback: a refresh-token identity is transient and rotates — freezing it as the
        // partition key would strand the account in a per-token partition after the next refresh.
        guard let token: AccessToken = accessTokenService.token() else { return nil }
        return Self.stableAccountKey("refresh:\(token.refreshToken)")
      }
      let key = Self.stableAccountKey("username:\(user.username.lowercased())")
      defaults.set(key, forKey: accountKeyDefaultsKey)
      return key
    }
    let recentsRepository = UserDefaultsRecentSearchRepository(defaults: defaults)
    let mediaDetailCache = MediaDetailCache(directory: MediaDetailCache.defaultDirectory())
    let bookmarkPageCache = BookmarkPageCache(directory: BookmarkPageCache.defaultDirectory())
    let homeFeedCache = HomeFeedCache(directory: HomeFeedCache.defaultDirectory())
    let authState = AuthState(
      authService: authService,
      accessTokenService: accessTokenService,
      deviceService: deviceService,
      onAuthorized: { [libraryState] in
        await libraryState.activateAccount(key: await accountKeyProvider())
      },
      onLogout: {
        [libraryState, mediaDetailCache, bookmarkPageCache, homeFeedCache, localProgressStore, recentsRepository] in
        await libraryState.resetForLogout()
        defaults.removeObject(forKey: accountKeyDefaultsKey)
        // Session-scoped state must not survive into the next account; the Anime365 session is
        // untouched (ADR-0003 §5).
        await localProgressStore.clear(provider: .kinoPub)
        mediaDetailCache.clearAll()
        bookmarkPageCache.clearAll()
        homeFeedCache.clearAll()
        recentsRepository.clear()
      })
    let providerAccounts = ProviderAccounts(
      authState: authState,
      sessions: providerSessionStore,
      anime365Credentials: anime365Provider.credentialsBox)
    let networkMonitor = NetworkMonitor(isOnline: true, startMonitoring: true)
    let settingsPersistence = UserDefaultsAppearanceSettingsPersistence(defaults: defaults)
    let appearanceSettings = AppearanceSettings(persistence: settingsPersistence)
    let windowSettings = WindowSettings(
      persistence: settingsPersistence,
      windowLevel: .live)
    let sectionVisibility = SectionVisibilityStore(
      persistence: UserDefaultsSectionVisibilityPersistence(defaults: defaults))
    let playerWindowCoordinator = PlayerWindowCoordinator()

    let storageRepository = StorageUsageRepository(
      fileMetadata: fileMetadata,
      imageCache: imageCacheActions,
      epgService: epgService)
    let storageService = makeStorageUsageService(
      database: downloadedFilesDatabase,
      repository: storageRepository)
    let featureFactories = makeFeatureFactories(
      authService: authService,
      contentService: contentService,
      epgService: epgService,
      collectionsRepository: collectionsRepository,
      deviceService: deviceService,
      accountProfile: accountProfile,
      actionsService: actionsService,
      historyRepository: LocalFirstHistoryRepository(
        provider: HistoryRepositoryAdapter(client: apiClient),
        localEntries: { await localProgressStore.allEntries() },
        resolveSummary: resolveSummaryForLocalFirst,
        clearLocal: { await localProgressStore.clear($0) }),
      bookmarkItemsRepository: LocalFirstBookmarkItemsRepository(
        provider: BookmarkItemsRepositoryAdapter(client: apiClient),
        localItemIDs: { folderID in await libraryState.localItemIDs(in: folderID) },
        resolveSummary: resolveSummaryForLocalFirst),
      watchingRepository: MergedWatchingRepository(
        kino: WatchingRepositoryAdapter(client: apiClient),
        anime365: anime365Provider.watching,
        isAnime365Authorized: { await providerGate.isAuthorized(.anime365) }),
      homeFeedRepository: MergedHomeFeedRepository(
        kino: HomeFeedRepositoryAdapter(client: apiClient),
        anime365: anime365Provider.catalog,
        isAnime365Authorized: { await providerGate.isAuthorized(.anime365) }),
      searchRepository: aggregatingSearchRepository,
      kinoSearchAdapter: kinoSearchAdapter,
      catalogRepository: CatalogRepositoryAdapter(client: apiClient),
      mediaDetailsRepository: MediaDetailsRepositoryAdapter(client: apiClient),
      recentsRepository: recentsRepository,
      mediaDetailCache: mediaDetailCache,
      bookmarkPageCache: bookmarkPageCache,
      homeFeedCache: homeFeedCache,
      mediaSession: mediaSession,
      commentsRepository: CommentsRepositoryAdapter(client: apiClient),
      extrasService: KinopoiskExtrasAdapter(service: KinopoiskExtrasService(session: auxiliarySession)),
      episodeRatingsService: IMDbEpisodeRatingsService(session: auxiliarySession),
      downloadedFilesDatabase: downloadedFilesDatabase,
      downloadManager: downloadManager,
      seasonDownloadManager: seasonDownloadManager,
      localProgressStore: localProgressStore,
      libraryState: libraryState,
      preferences: preferences,
      providerPreferenceStore: providerPreferenceStore,
      anime365Provider: anime365Provider,
      providerSessionStore: providerSessionStore,
      providerAccounts: providerAccounts,
      animeConfig: animeConfig,
      homeBrowseSettings: homeBrowseSettings,
      fileMetadata: fileMetadata,
      fileReveal: .live,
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
      homeBrowseSettings: homeBrowseSettings,
      windowSettings: windowSettings,
      sectionVisibility: sectionVisibility,
      playerWindowCoordinator: playerWindowCoordinator,
      libraryState: libraryState,
      accountProfile: accountProfile,
      featureFactories: featureFactories,
      imageLoader: ImagePipelineLoader(cache: imageCache),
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
    // Every network session in the preview graph goes through the blocking URL protocol — an
    // accidental remote call becomes a deterministic failure instead of a production request.
    let sessionConfiguration = URLSessionConfiguration.ephemeral
    sessionConfiguration.urlCache = nil
    sessionConfiguration.protocolClasses = [PreviewBlockingURLProtocol.self]
    let previewSession = URLSession(configuration: sessionConfiguration)

    let accessTokenService = AccessTokenServiceMock()
    let preferences = InMemoryUserPreferences()
    let previewPreferences = makePreviewDefaults()
    let animeConfig = Anime365Config(defaults: previewPreferences)
    let anime365Provider = Anime365Provider(
      session: previewSession,
      storage: KeychainStorageImpl(defaults: makePreviewDefaults()),
      appIDProvider: { animeConfig.appID() })
    let providerSessionStore = ProviderSessionStore(
      authenticators: [.anime365: anime365Provider.authentication])
    let providerPreferenceStore = ProviderPreferenceStore(
      defaults: UserDefaults(suiteName: "KinoPubPreview.\(UUID().uuidString)") ?? .standard,
      defaultOrder: [.kinoPub])
    let homeBrowseSettings = HomeBrowseSettings(defaults: makePreviewDefaults())
    let fileMetadata = InMemoryFileMetadataReader()
    let notificationCenter = NotificationCenter()
    let clock = AppClock.fixed(Date(timeIntervalSince1970: 1_700_000_000))

    let fileSaver = InMemoryFileSaver()
    let downloadedFilesDatabase = DownloadedFilesDatabase<DownloadMeta>(
      inMemoryFiles: [],
      fileLocation: fileSaver)
    let downloadNotifications = NoopDownloadNotifications()
    let (downloadManager, seasonDownloadManager) = makeDownloadStack(
      fileSaver: fileSaver,
      database: downloadedFilesDatabase,
      notifications: downloadNotifications,
      sessionConfiguration: sessionConfiguration)

    let actionsService = UserActionsServiceMock()
    let contentService = VideoContentServiceMock()
    let epgService = EPGServiceMock()
    let collectionsRepository = CollectionsRepositoryStub()
    let deviceService = DeviceServiceMock()
    let userService = UserServiceMock()
    let authService = AuthorizationServiceMock()
    let localProgressStore = LocalWatchProgressStore(inMemoryWith: clock.now)
    let libraryAdapter = KinoPubLibraryAdapter(actionsService: actionsService)
    let libraryRepository = LibraryRepository(
      synchronizer: libraryAdapter,
      persistenceFileURL: nil)
    let libraryState = LibraryViewState(
      repository: libraryRepository,
      folderSession: libraryAdapter,
      downloadManager: downloadManager,
      downloadedFilesDatabase: downloadedFilesDatabase,
      fileMetadata: fileMetadata)

    let navigationState = NavigationState()
    let errorHandler = ErrorHandler()
    let accountProfile = AccountProfileState(userService: userService, errorHandler: errorHandler)
    let authState = AuthState(
      authService: authService,
      accessTokenService: accessTokenService,
      deviceService: deviceService)
    let providerAccounts = ProviderAccounts(
      authState: authState,
      sessions: providerSessionStore,
      anime365Credentials: anime365Provider.credentialsBox)
    let networkMonitor = NetworkMonitor(isOnline: true, startMonitoring: false)
    let settingsPersistence = InMemoryAppearanceSettingsPersistence()
    let appearanceSettings = AppearanceSettings(persistence: settingsPersistence)
    let windowSettings = WindowSettings(
      persistence: settingsPersistence,
      windowLevel: .disabled)
    let sectionVisibility = SectionVisibilityStore(
      persistence: InMemorySectionVisibilityPersistence())
    let playerWindowCoordinator = PlayerWindowCoordinator()

    let previewCacheDirectory = FileManager.default.temporaryDirectory
      .appendingPathComponent("preview-cache-\(UUID().uuidString)")
    let mediaDetailCache = MediaDetailCache(
      directory: previewCacheDirectory.appendingPathComponent("MediaDetailCache"))
    let bookmarkPageCache = BookmarkPageCache(
      directory: previewCacheDirectory.appendingPathComponent("BookmarkPageCache"))
    let homeFeedCache = HomeFeedCache(
      directory: previewCacheDirectory.appendingPathComponent("HomeFeedCache"))
    let featureFactories = makeFeatureFactories(
      authService: authService,
      contentService: contentService,
      epgService: epgService,
      collectionsRepository: collectionsRepository,
      deviceService: deviceService,
      accountProfile: accountProfile,
      actionsService: actionsService,
      historyRepository: HistoryRepositoryStub(),
      bookmarkItemsRepository: BookmarkItemsRepositoryStub(),
      watchingRepository: WatchingRepositoryStub(),
      homeFeedRepository: HomeFeedRepositoryStub(),
      searchRepository: SearchRepositoryStub(),
      kinoSearchAdapter: SearchRepositoryStub(),
      catalogRepository: CatalogRepositoryStub(),
      mediaDetailsRepository: MediaDetailsRepositoryStub(),
      recentsRepository: InMemoryRecentSearchRepository(),
      mediaDetailCache: mediaDetailCache,
      bookmarkPageCache: bookmarkPageCache,
      homeFeedCache: homeFeedCache,
      mediaSession: previewSession,
      commentsRepository: PreviewCommentsRepository(),
      extrasService: EmptyMediaExtrasService(),
      episodeRatingsService: NoopEpisodeRatingsService(),
      downloadedFilesDatabase: downloadedFilesDatabase,
      downloadManager: downloadManager,
      seasonDownloadManager: seasonDownloadManager,
      localProgressStore: localProgressStore,
      libraryState: libraryState,
      preferences: preferences,
      providerPreferenceStore: providerPreferenceStore,
      anime365Provider: anime365Provider,
      providerSessionStore: providerSessionStore,
      providerAccounts: providerAccounts,
      animeConfig: animeConfig,
      homeBrowseSettings: homeBrowseSettings,
      fileMetadata: fileMetadata,
      fileReveal: .disabled,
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
      homeBrowseSettings: homeBrowseSettings,
      windowSettings: windowSettings,
      sectionVisibility: sectionVisibility,
      playerWindowCoordinator: playerWindowCoordinator,
      libraryState: libraryState,
      accountProfile: accountProfile,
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

  /// Transient, unique `UserDefaults` suite so previews/tests never touch the real preferences.
  private static func makePreviewDefaults() -> UserDefaults {
    guard let defaults = UserDefaults(suiteName: "KinoPubPreview.\(UUID().uuidString)") else {
      preconditionFailure("Unable to create isolated preview preferences")
    }
    return defaults
  }

  /// Stable, filesystem-safe per-account partition key. String.hashValue is randomized per
  /// process, so a real digest is required for cross-launch stability.
  private static func stableAccountKey(_ identity: String) -> String {
    let digest = SHA256.hash(data: Data(identity.utf8))
    return "u" + digest.prefix(16).map { String(format: "%02x", $0) }.joined()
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
    collectionsRepository: any CollectionsRepository,
    deviceService: DeviceService,
    accountProfile: AccountProfileState,
    actionsService: UserActionsService,
    historyRepository: any HistoryRepository,
    bookmarkItemsRepository: any BookmarkFolderItemsRepository,
    watchingRepository: any WatchingRepository,
    homeFeedRepository: any HomeFeedRepository,
    searchRepository: any SearchRepository,
    kinoSearchAdapter: any SearchRepository,
    catalogRepository: any CatalogRepository,
    mediaDetailsRepository: any MediaDetailsRepository,
    recentsRepository: any RecentSearchRepository,
    mediaDetailCache: MediaDetailCache,
    bookmarkPageCache: BookmarkPageCache,
    homeFeedCache: HomeFeedCache,
    mediaSession: URLSession,
    commentsRepository: any CommentsRepository,
    extrasService: any MediaExtrasProviding,
    episodeRatingsService: any EpisodeRatingsService,
    downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>,
    downloadManager: DownloadManager<DownloadMeta>,
    seasonDownloadManager: SeasonDownloadManager,
    localProgressStore: LocalWatchProgressStore,
    libraryState: LibraryViewState,
    preferences: any UserPreferences,
    providerPreferenceStore: ProviderPreferenceStore,
    anime365Provider: Anime365Provider,
    providerSessionStore: ProviderSessionStore,
    providerAccounts: ProviderAccounts,
    animeConfig: Anime365Config,
    homeBrowseSettings: HomeBrowseSettings,
    fileMetadata: any FileMetadataReading,
    fileReveal: FileRevealAction,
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
    let newEpisodesProvider = NewEpisodesProvider(contentService: contentService)
    let providerGate = ProviderGate.live(providerSessionStore)
    return FeatureFactories(
      providerPreferenceStore: providerPreferenceStore,
      providerAccounts: providerAccounts,
      animeConfig: animeConfig,
      auth: AuthFeatureFactory(
        authService: authService,
        authState: authState,
        errorHandler: errorHandler,
        platform: authorizationPlatform,
        pollingClock: authorizationPollingClock),
      browse: BrowseFeatureFactory(
        contentService: contentService,
        homeFeedRepository: homeFeedRepository,
        homeCache: homeFeedCache,
        watchingRepository: watchingRepository,
        secondaryWatching: anime365Provider.watching,
        providerGate: providerGate,
        newEpisodesProvider: newEpisodesProvider,
        libraryState: libraryState,
        epgService: epgService,
        collectionsRepository: collectionsRepository,
        searchRepository: searchRepository,
        catalogRepository: catalogRepository,
        filterOptions: KinoPubFilterOptionsProvider(contentService: contentService),
        recentsRepository: recentsRepository,
        localProgressStore: localProgressStore,
        authState: authState,
        errorHandler: errorHandler,
        clock: clock,
        homeSettings: homeBrowseSettings),
      library: LibraryFeatureFactory(
        contentService: contentService,
        actionsService: actionsService,
        historyRepository: historyRepository,
        bookmarkItemsRepository: bookmarkItemsRepository,
        localProgressStore: localProgressStore,
        libraryState: libraryState,
        bookmarkPageCache: bookmarkPageCache,
        authState: authState,
        errorHandler: errorHandler),
      media: MediaFeatureFactory(
        contentService: contentService,
        searchRepository: searchRepository,
        kinoSearchAdapter: kinoSearchAdapter,
        mediaDetailsRepository: mediaDetailsRepository,
        anime365Catalog: anime365Provider.catalog,
        anime365Animelist: anime365Provider.animelist,
        anime365Playback: anime365Provider.playback,
        anime365Watching: anime365Provider.watching,
        anime365Recommendations: Anime365RecommendationAdapter(
          catalog: anime365Provider.catalog),
        imdbTrailerProvider: IMDbTrailerProvider(session: mediaSession),
        actionsService: actionsService,
        downloadManager: downloadManager,
        downloadedFilesDatabase: downloadedFilesDatabase,
        localProgressStore: localProgressStore,
        seasonDownloadManager: seasonDownloadManager,
        libraryState: libraryState,
        commentsRepository: commentsRepository,
        extrasService: extrasService,
        reviewsProvider: AniListReviewsProvider(session: mediaSession),
        imagesProvider: IMDbImagesProvider(session: mediaSession),
        episodesProvider: IMDbEpisodesProvider(session: mediaSession),
        creditsProvider: IMDbCreditsProvider(session: mediaSession),
        imdbSearchProvider: IMDbSearchProvider(session: mediaSession),
        episodeRatingsService: episodeRatingsService,
        preferences: preferences,
        fileMetadata: fileMetadata,
        playbackActivity: playbackActivity,
        makeRemoteCommands: makeRemoteCommands,
        makeNotificationCenter: makeNotificationCenter,
        errorHandler: errorHandler,
        mediaDetailCache: mediaDetailCache),
      downloads: DownloadsFeatureFactory(
        downloadsDatabase: downloadedFilesDatabase,
        downloadManager: downloadManager,
        fileMetadata: fileMetadata,
        fileReveal: fileReveal,
        storageUsageService: storageService),
      profile: ProfileFeatureFactory(
        deviceService: deviceService,
        preferences: preferences,
        lifecycle: lifecycle,
        authState: authState,
        errorHandler: errorHandler))
  }

  /// Shared download stack wiring (manager + season groups + finish/fail callbacks), used by both
  /// the production graph and the preview graph.
  @MainActor
  private static func makeDownloadStack(
    fileSaver: FileSaving,
    database: DownloadedFilesDatabase<DownloadMeta>,
    controlDatabase: DownloadsControlDatabase<DownloadMeta>? = nil,
    notifications: any DownloadNotifying,
    sessionConfiguration: URLSessionConfiguration? = nil
  ) -> (downloadManager: DownloadManager<DownloadMeta>, seasonDownloadManager: SeasonDownloadManager) {
    let downloadManager = DownloadManager<DownloadMeta>(
      fileSaver: fileSaver,
      database: database,
      controlDatabase: controlDatabase,
      sessionConfiguration: sessionConfiguration)
    let seasonDownloadManager = SeasonDownloadManager(
      downloadManager: downloadManager,
      notifications: notifications)
    connectDownloadCallbacks(
      downloadManager: downloadManager,
      seasonDownloadManager: seasonDownloadManager,
      notifications: notifications)
    return (downloadManager, seasonDownloadManager)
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
    repository: StorageUsageRepository
  ) -> StorageUsageService {
    StorageUsageService(
      load: {
        let downloadURLs = (database.readData() ?? []).map { database.localFileURL(for: $0) }
        return await repository.usage(downloadURLs: downloadURLs)
      },
      clearImageCache: { await repository.clearImageCache() },
      clearEPGCache: { await repository.clearEPGCache() })
  }
}

// The Anime365 catalog participates in the merged home feed through a capability (ADR-0002 §5);
// the composition root owns the concrete adapter.
extension Anime365CatalogAdapter: SecondaryHomeFeedProviding {
  func currentYearReleases(
    year: Int,
    limit: Int,
    forceRefresh: Bool
  ) async throws -> [MediaSummary] {
    try await mediaSummaries(
      query: MediaQuery(year: String(year), limit: limit),
      forceRefresh: forceRefresh).items
  }
}

private struct PreviewCommentsRepository: CommentsRepository {
  func comments(for mediaID: Int) async throws -> [KinoPubDomain.Comment] { [] }
}
