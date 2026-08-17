//
//  MediaItemModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 2.08.2023.
//

import Foundation
import SwiftUI
import KinoPubDomain
import OSLog
import KinoPubLogging
import KinoPubKit
import KinoPubUI

/// The current user's like/dislike choice for a title (this session only).
public enum UserVote: Equatable {
  case none, up, down
}

@MainActor
class MediaItemModel: ObservableObject {

  /// Loads provider-neutral details for a qualified content id (provider dispatch at composition).
  private let detailsLoader: @Sendable (ContentID) async throws -> MediaDetails
  /// Optional best-effort server-side watch-state mirror (e.g. Anime365 animelist status). The
  /// local library stays authoritative; a failed sync never fails the local toggle.
  /// Best-effort mirror of the watched state to the provider's site (Anime365 animelist: status +
  /// the watched-episode count). Local state is authoritative; a failed sync never fails the toggle.
  private let watchStateSyncer: (@Sendable (ContentID, Bool, Int?, Int?) async -> Void)?
  /// Optional IMDb trailer fallback for providers without their own trailers (Anime365).
  private let trailerProvider: (any TrailerProviding)?
  private let imdbSearchProvider: (any IMDbSearchProviding)?
  private let imdbIDCache: (any IMDbIDCaching)?
  private let franchiseProvider: (any FranchiseProviding)?
  private let franchiseSeasonRouteProvider: (@MainActor @Sendable (ContentID) -> (any Hashable)?)?
  /// Last-known detail screen state: the screen opens from it instantly, then refreshes.
  private let detailCache: MediaDetailCache?
  /// Resolves a provider trailer episode's stream (Anime365 preview entries); nil for providers
  /// with a direct trailer URL.
  private let trailerResolver: (@Sendable (ContentID, EpisodeID) async -> URL?)?
  private let episodesProvider: any IMDbEpisodesProviding
  private let creditsProvider: any IMDbCreditsProviding
  private let recommendationsRepository: any RecommendationRepository
  private let downloadManager: DownloadManager<DownloadMeta>
  private let errorHandler: ErrorHandler
  private let libraryState: LibraryViewState
  private let seasonDownloadManager: SeasonDownloadManager
  private let episodeRatingsService: any EpisodeRatingsService
  public let linkProvider: NavigationLinkProvider
  public let mediaItemId: Int
  /// The qualified content identity (provider dispatch stays in the composition).
  /// Provider-qualified identity of this item; views use it for provider-aware library intents.
  public let contentID: ContentID
  /// Resolves direct-download renditions per episode; nil when details already carry the files
  /// (kino.pub). Provider policy is decided at composition, never in this model.
  private let downloadFileProvider: (@Sendable (ContentID, EpisodeID?) async throws -> [PlaybackFile])?
  /// Hero watchlist control shows for every title of this provider (Anime365); kino.pub keeps the
  /// series-only rule. Decided at composition.
  private let showsWatchlistForAnyKind: Bool

  /// Provider-neutral projection of the loaded item; drives every section input.
  @Published public private(set) var details: MediaDetails?
  /// Trailer resolved from IMDb when the provider has none (e.g. Anime365). Signed URLs expire.
  @Published public private(set) var imdbTrailerURL: URL?
  /// IMDb id resolved by search (Anime365 has none natively); also the cross-provider WorkKey ref.
  @Published public private(set) var resolvedIMDbID: String?
  /// The IMDb video thumbnail for the trailer card (fallback: the poster).
  @Published public private(set) var imdbTrailerThumbnailURL: URL?
  /// IMDb principal cast/director names (Anime365 carries none).
  @Published private var imdbCastNames: [String] = []
  @Published private var imdbDirectorNames: [String] = []
  /// IMDb episode metadata (title/runtime/still) keyed by episode number (Anime365's own data
  /// has generic "1 серия" labels, no runtimes and no per-episode art).
  @Published private var episodeMetadata: [Int: IMDbEpisodeInfo] = [:]
  /// The franchise watch order from the provider's site ("Порядок просмотра:" — sibling seasons).
  @Published private(set) var franchiseSeasons: [FranchiseSeason] = []
  /// Sibling seasons' details (episodes), keyed by series id; the current series is `details`.
  @Published private(set) var franchiseDetails: [Int: MediaDetails] = [:]
  /// The season selected in the merged franchise view (nil = the current series' season).
  @Published public var selectedFranchiseID: Int?
  @Published public var itemLoaded: Bool = false
  /// Per-episode IMDb ratings (data only — kept regardless of the visibility toggle so the cache
  /// preserves them and turning the toggle on needs no network round trip).
  @Published public private(set) var episodeRatings: [EpisodeRatingKey: Double] = [:]
  /// Whether episode IMDb rating badges are visible. The data above is always kept; this flag
  /// gates only what `episodeDisplays` passes to the cards, so toggling never throws data away.
  @Published private var showsEpisodeRatings = false
  /// The user's like/dislike for this title this session. kino.pub voting is ONE-TIME (you can't
  /// change a cast vote), and there's no API to read a prior vote, so this starts `.none` each session.
  @Published public var myVote: UserVote = .none
  /// Like / dislike counts shown next to the ratings — seeded from the item, refreshed after a vote.
  @Published public var likeCount: Int = 0
  @Published public var dislikeCount: Int = 0
  /// Transient typed message shown as a toast (e.g. after toggling a bookmark).
  @Published public var toastMessage: ToastMessage?
  @Published public private(set) var preferredThreeDMode: ThreeDMode
  /// Supplementary shelves load independently so failures do not blank the primary details.
  public let recommendations: MediaRecommendationsLoader
  /// Kinopoisk facts, reviews, crew, and stills load independently from primary details.
  public let extras: MediaExtrasLoader
  private let preferences: any UserPreferences
  public var primaryDirector: String? { directorNames.first }
  public var primaryActor: String? { castNames.first }

  /// Effective watched state for an episode (client optimistic override first, then server data).
  public func isEpisodeWatched(_ episode: MediaEpisode, season: Int) -> Bool {
    let locallyFinished = localProgressStore.entry(
      for: contentID,
      season: season,
      episode: episode.number)?.finished == true
    return libraryState.episodeWatched(
      episodeId: episode.id,
      serverWatched: episode.watched || locallyFinished)
  }

  /// Effective watched state for a movie (client optimistic override first, then server data).
  public var isMovieWatched: Bool {
    libraryState.movieWatched(
      itemId: contentID,
      serverWatched: details?.videos.first?.watched ?? false)
  }

  private let localProgressStore: LocalWatchProgressStore
  /// Bumped when the screen reappears (e.g. back from the player) so the local-progress overlay
  /// re-reads the store immediately, before the authoritative server refetch returns.
  @Published private var localProgressTick: Int = 0
  /// The season the user picked in the episode shelf. Lives here rather than in the section's
  /// `@State` so it survives the player push/pop round trip — the player is pushed on top of this
  /// page and popping it must not reset the user's season choice.
  @Published public var selectedSeasonNumber: Int?

  // MARK: - Local watch progress overlay (instant resume feedback, "Netflix-style")

  /// The locally recorded resume point for THIS item, if any. The store keeps one entry per item
  /// (the most-recently-watched video/episode), keyed by `(season, episode)`.
  private var localEntry: LocalWatchEntry? {
    localProgressStore.allEntries().first { $0.id == contentID }
  }

  /// Locally recorded resume position (seconds) for a specific video/episode of this item, or 0.
  /// Movie matches by id (season nil); an episode requires an exact `(season, episode)` match.
  public func localResumeSeconds(season: Int?, episode: Int?) -> Int {
    guard let entry = localProgressStore.entry(for: contentID, season: season, episode: episode) else { return 0 }
    return Int(entry.position)
  }

  /// Local progress fraction [0,1] for a specific video/episode, or nil if nothing recorded.
  public func localProgressFraction(season: Int?, episode: Int?) -> Double? {
    localProgressStore.entry(for: contentID, season: season, episode: episode)?.progress
  }

  /// For a series with no server-side continue point yet, the (season, episode) to resume based on
  /// the local store — so the play button reads "Continue" instantly after watching, pre-refetch.
  public func localSeriesContinue() -> (season: MediaSeason, episode: MediaEpisode)? {
    guard let details, details.kind.isSeries, let entry = localEntry,
          let season = details.seasons.first(where: { $0.number == entry.season }),
          let episode = season.episodes.first(where: { $0.number == entry.episode })
    else { return nil }
    return (season, episode)
  }

  /// Call when the detail screen reappears (returning from the player). Re-reads local progress for
  /// instant feedback and refetches authoritative server progress. No-op before the first load,
  /// which is handled by `fetchData()` in the view's `.task`.
  func refreshOnReappear() {
    guard itemLoaded else { return }
    localProgressTick &+= 1
    fetchData(includeSupplementary: false)
  }

  // MARK: - Episodes shelf (domain render data)

  /// Applies the last-known cached state (details, franchise, IMDb enrichment).
  private func apply(_ cached: MediaDetailCacheEntry) {
    if let details = cached.details { self.details = details }
    if !cached.franchiseSeasons.isEmpty {
      franchiseSeasons = cached.franchiseSeasons
      franchiseDetails = cached.franchiseDetails
    }
    resolvedIMDbID = cached.imdbID
    episodeMetadata = cached.episodeMetadata
    imdbCastNames = cached.imdbCastNames
    imdbDirectorNames = cached.imdbDirectorNames
    imdbTrailerURL = cached.imdbTrailerURL
    imdbTrailerThumbnailURL = cached.imdbTrailerThumbnailURL
    episodeRatings = Dictionary(
      uniqueKeysWithValues: cached.episodeRatings.compactMap { key, value -> (EpisodeRatingKey, Double)? in
        let parts = key.split(separator: "-")
        guard parts.count == 2, let season = Int(parts[0]), let episode = Int(parts[1]) else { return nil }
        return (EpisodeRatingKey(season: season, episode: episode), value)
      })
  }

  /// Persists the current state as the last-known cache entry.
  private func saveCache() {
    guard let detailCache else { return }
    detailCache.save(contentID: contentID, entry: MediaDetailCacheEntry(
      details: details,
      franchiseSeasons: franchiseSeasons,
      franchiseDetails: franchiseDetails,
      imdbID: resolvedIMDbID,
      episodeMetadata: episodeMetadata,
      imdbCastNames: imdbCastNames,
      imdbDirectorNames: imdbDirectorNames,
      imdbTrailerURL: imdbTrailerURL,
      imdbTrailerThumbnailURL: imdbTrailerThumbnailURL,
      episodeRatings: Dictionary(uniqueKeysWithValues: episodeRatings.map {
        ("\($0.key.season)-\($0.key.episode)", $0.value)
      })))
  }

  /// The IMDb position offset of a franchise season: the franchise-wide IMDb entry numbers the
  /// seasons continuously (S1 1..23, S2 24..47, S3 48..61), so a season's episode #N maps to
  /// position `offset + N`. The offsets are the cumulative episode counts of the earlier seasons.
  func seasonIMDbOffset(season: Int) -> Int {
    guard let index = franchiseSeasons.firstIndex(where: { $0.number == season }) else { return 0 }
    return franchiseSeasons[..<index].compactMap(\.episodeCount).reduce(0, +)
  }

  /// The season number of the current (opened) series, used as the default franchise selection.
  var currentFranchiseSeason: Int? {
    franchiseSeasons.first(where: { $0.contentID == contentID })?.number
  }

  /// The selected franchise season's merged details; falls back to the current series.
  var activeDetails: MediaDetails? {
    if franchiseSeasons.count > 1, let selectedFranchiseID {
      return seasonDetails(season: selectedFranchiseID) ?? details
    }
    return details
  }

  /// Season chips for the shelf picker. The franchise view lists the sibling seasons; the single
  /// series lists its own seasons. Empty for movies / series without seasons.
  func episodesDisplay() -> [MediaSeasonDisplay] {
    if franchiseSeasons.count > 1 {
      return franchiseSeasons.map {
        MediaSeasonDisplay(number: $0.number, title: "\(("Season".localized)) \($0.number)")
      }
    }
    guard let details, details.kind.isSeries, !details.seasons.isEmpty else { return [] }
    return details.seasons.map { MediaSeasonDisplay(number: $0.number, title: $0.title) }
  }

  /// Episode cards for one season. The model builds the play route, watched toggle, and download
  /// menu so the section stays provider-type-free.
  func episodeDisplays(in seasonNumber: Int) -> [MediaEpisodeDisplay] {
    // The franchise view passes a season number; the plain series passes its season number.
    let sourceDetails = franchiseSeasons.count > 1 ? (seasonDetails(season: seasonNumber) ?? details) : details
    guard let sourceDetails,
          let season = sourceDetails.seasons.first(where: { $0.number == seasonNumber })
            ?? sourceDetails.seasons.first
    else { return [] }
    let queue = heroPlayFacet.orderedEpisodes.compactMap { entry in
      let imdbTitle = self.episodeMetadata[self.imdbEpisodePosition(
        seasonNumber: entry.season.number,
        episodeNumber: entry.episode.number,
        sourceDetails: sourceDetails)]?.title
      return PlaybackItemMapping.map(
        episode: entry.episode,
        seasonNumber: entry.season.number,
        details: sourceDetails,
        episodeTitle: imdbTitle)
    }
    return season.episodes.map { episode in
      let watched = isEpisodeWatched(episode, season: season.number)
      let imdbPosition = imdbEpisodePosition(
        seasonNumber: season.number,
        episodeNumber: episode.number,
        sourceDetails: sourceDetails)
      let imdb = episodeMetadata[imdbPosition]
      let imdbTitle = imdb?.title?.isEmpty == false ? imdb?.title : nil
      let resolvedDuration = imdb?.durationSeconds ?? episode.durationSeconds
      return MediaEpisodeDisplay(
        id: episode.id,
        thumbnail: (imdb?.imageURL ?? episode.thumbnailURL)?.absoluteString ?? "",
        overline: "\(("Season".localized)) \(season.number) · \(("Episode".localized)) \(episode.number)",
        title: imdbTitle ?? episode.title,
        duration: resolvedDuration,
        progress: episodeProgress(episode, in: season),
        imdbRating: showsEpisodeRatings
          ? episodeRating(for: episode, seasonNumber: season.number, imdbPosition: imdbPosition)
          : nil,
        watched: watched,
        downloadItemId: mediaItemId,
        downloadVideo: episode.number,
        downloadSeason: season.number,
        playIntent: PlaybackItemMapping.map(
          episode: episode,
          seasonNumber: season.number,
          details: sourceDetails,
          episodeTitle: imdbTitle)
          .map { PlaybackIntent(item: $0, episodeQueue: queue) },
        toggleWatched: { [weak self] in
          self?.toggleEpisodeWatched(episode: episode, season: season.number)
        },
        downloadMenu: { AnyView(self.downloadMenus.episodeDownloadMenu(
          seasonNumber: season.number, episodeNumber: episode.number)) },
        preview: { AnyView(self.downloadMenus.episodePreviewContent(
          seasonNumber: season.number, episodeNumber: episode.number,
          progress: self.episodeProgress(episode, in: season))) }
      )
    }
  }

  /// The most recently watched (or in-progress) episode across all seasons — drives the initial
  /// season selection and the resume auto-scroll.
  var resumeEpisode: (season: Int, episodeID: Int)? {
    guard let details, details.kind.isSeries else { return nil }
    var best: (season: Int, episodeID: Int)?
    for season in details.seasons {
      for episode in season.episodes where episode.watched || episode.watching.position > 0 {
        let candidate = (season.number, episode.id.integerValue ?? 0)
        if let current = best {
          if (candidate.0, candidate.1) > (current.0, current.1) { best = candidate }
        } else {
          best = candidate
        }
      }
    }
    return best
  }

  /// Key for the episode-ratings fetch task id (reruns when the visible setting or the imdb id
  /// change). The resolved id is included because Anime365 titles carry none natively — the id
  /// only appears after the IMDb search resolves, and the task must re-run once it does.
  var episodeRatingsTaskKey: String {
    resolvedIMDbID ?? details?.metadata.externalIDs.imdb ?? ""
  }

  /// Maps a local (season, episode) to the IMDb entry's global episode position. Franchise-wide
  /// entries number all episodes continuously (S1 1..23, S2 24..47) and plain multi-season titles
  /// number across seasons too, so a season's episode sits after every earlier season's episodes.
  /// Single-season titles map episode N straight to position N.
  private func imdbEpisodePosition(seasonNumber: Int, episodeNumber: Int, sourceDetails: MediaDetails) -> Int {
    if franchiseSeasons.count > 1 {
      return seasonIMDbOffset(season: seasonNumber) + episodeNumber
    }
    if sourceDetails.seasons.count > 1 {
      let priorCount = sourceDetails.seasons
        .filter { $0.number < seasonNumber }
        .reduce(0) { $0 + $1.episodes.count }
      return priorCount + episodeNumber
    }
    return episodeNumber
  }

  private func episodeProgress(_ episode: MediaEpisode, in season: MediaSeason) -> Double? {
    if isEpisodeWatched(episode, season: season.number) { return 1.0 }
    let serverProgress = episode.watching.position > 0 ? episode.watching.fraction : nil
    let localProgress = localProgressFraction(season: season.number, episode: episode.number)
    guard let best = [serverProgress, localProgress].compactMap({ $0 }).max() else { return nil }
    return min(max(best, 0.02), 1.0)
  }

  // MARK: - Cast / crew

  /// Actor names parsed from the comma-separated `cast` field (trimmed, non-empty). IMDb credits
  /// repeat a person per role, so duplicates are collapsed case-insensitively.
  public var castNames: [String] {
    let base = imdbCastNames.isEmpty
      ? MediaMetadataDisplay.names(from: details?.metadata.cast)
      : imdbCastNames
    return Self.uniquePreservingOrder(base)
  }

  /// Director names parsed from the comma-separated `director` field.
  public var directorNames: [String] {
    let base = imdbDirectorNames.isEmpty
      ? MediaMetadataDisplay.names(from: details?.metadata.director)
      : imdbDirectorNames
    return Self.uniquePreservingOrder(base)
  }

  /// De-dupes display names while preserving their first-seen order (grids key on the names).
  private static func uniquePreservingOrder(_ names: [String]) -> [String] {
    var seen = Set<String>()
    return names.filter { seen.insert($0.lowercased()).inserted }
  }

  // MARK: - Tappable metadata routes

  private func facetQuery(genres: [Int] = [], countries: [Int] = [], year: String? = nil) -> MediaQuery {
    MediaQuery(
      kind: details?.kind,
      genre: genres.first.map(String.init),
      country: countries.first.map(String.init),
      year: year)
  }

  /// Route to a catalog filtered by a single genre.
  func genreRoute(id: Int, title: String) -> (any Hashable)? {
    linkProvider.filteredCatalog(query: facetQuery(genres: [id]), title: title)
  }

  /// Route to a catalog filtered by a single country.
  func countryRoute(id: Int, title: String) -> (any Hashable)? {
    linkProvider.filteredCatalog(query: facetQuery(countries: [id]), title: title)
  }

  /// Route to a catalog filtered by a release year.
  func yearRoute(_ year: Int) -> (any Hashable)? {
    linkProvider.filteredCatalog(query: facetQuery(year: "\(year)"), title: "\(year)")
  }

  /// Route to a person search for an actor (kino.pub `field=cast`).
  func actorRoute(_ name: String) -> (any Hashable)? {
    linkProvider.personSearch(query: name, field: "cast", title: name)
  }

  /// Route to a person search for a director (kino.pub `field=director`).
  func directorRoute(_ name: String) -> (any Hashable)? {
    linkProvider.personSearch(query: name, field: "director", title: name)
  }

  init(
    mediaItemId: Int,
    contentID: ContentID? = nil,
    detailsLoader: @escaping @Sendable (ContentID) async throws -> MediaDetails,
    watchStateSyncer: (@Sendable (ContentID, Bool, Int?, Int?) async -> Void)? = nil,
    trailerProvider: (any TrailerProviding)? = nil,
    imdbSearchProvider: (any IMDbSearchProviding)? = NoopIMDbSearchProvider(),
    trailerResolver: (@Sendable (ContentID, EpisodeID) async -> URL?)? = nil,
    imdbIDCache: (any IMDbIDCaching)? = nil,
    franchiseProvider: (any FranchiseProviding)? = nil,
    franchiseSeasonRouteProvider: (@MainActor @Sendable (ContentID) -> (any Hashable)?)? = nil,
    detailCache: MediaDetailCache? = nil,
    downloadFileProvider: (@Sendable (ContentID, EpisodeID?) async throws -> [PlaybackFile])? = nil,
    showsWatchlistForAnyKind: Bool = false,
    recommendationsRepository: any RecommendationRepository,
    downloadManager: DownloadManager<DownloadMeta>,
    linkProvider: NavigationLinkProvider,
    errorHandler: ErrorHandler,
    libraryState: LibraryViewState,
    localProgressStore: LocalWatchProgressStore,
    seasonDownloadManager: SeasonDownloadManager,
    episodeRatingsService: any EpisodeRatingsService,
    extrasService: any MediaExtrasProviding,
    reviewsProvider: any ReviewsProviding = NoopReviewsProvider(),
    imagesProvider: any IMDbImagesProviding = NoopIMDbImagesProvider(),
    episodesProvider: any IMDbEpisodesProviding = NoopIMDbEpisodesProvider(),
    creditsProvider: any IMDbCreditsProviding = NoopIMDbCreditsProvider(),
    preferences: any UserPreferences
  ) {
    self.detailsLoader = detailsLoader
    self.watchStateSyncer = watchStateSyncer
    self.trailerProvider = trailerProvider
    self.imdbSearchProvider = imdbSearchProvider
    self.imdbIDCache = imdbIDCache
    self.franchiseProvider = franchiseProvider
    self.franchiseSeasonRouteProvider = franchiseSeasonRouteProvider
    self.detailCache = detailCache
    self.trailerResolver = trailerResolver
    self.downloadFileProvider = downloadFileProvider
    self.showsWatchlistForAnyKind = showsWatchlistForAnyKind
    self.episodesProvider = episodesProvider
    self.creditsProvider = creditsProvider
    self.recommendationsRepository = recommendationsRepository
    self.mediaItemId = mediaItemId
    self.contentID = contentID ?? LegacyMediaIdentity.contentIDOrFallback(for: mediaItemId)
    self.linkProvider = linkProvider
    self.errorHandler = errorHandler
    self.downloadManager = downloadManager
    self.libraryState = libraryState
    self.localProgressStore = localProgressStore
    self.seasonDownloadManager = seasonDownloadManager
    self.episodeRatingsService = episodeRatingsService
    self.recommendations = MediaRecommendationsLoader(
      repository: recommendationsRepository,
      errorHandler: errorHandler)
    self.extras = MediaExtrasLoader(
      extrasService: extrasService,
      reviewsProvider: reviewsProvider,
      imagesProvider: imagesProvider)
    self.preferences = preferences
    self.preferredThreeDMode = preferences.threeDMode
  }

  /// Test seam: injects the loaded details (the production path goes through `fetchData`).
  func injectDetails(_ details: MediaDetails) {
    self.details = details
    itemLoaded = true
  }

  func setEpisodeRatingsVisible(_ visible: Bool) {
    showsEpisodeRatings = visible
    // Only the display is gated; the cached data is never discarded, so a cached/offline screen
    // shows the stored ratings the moment the toggle flips on (no network round trip needed).
    guard visible,
          let imdbID = resolvedIMDbID ?? details?.metadata.externalIDs.imdb,
          !imdbID.isEmpty
    else { return }
    Task {
      if let fresh = try? await episodeRatingsService.ratings(imdbID: imdbID) {
        episodeRatings = fresh
      }
    }
  }

  /// The IMDb rating for one episode card, by local `(season, episode)` with a global-position
  /// fallback on `imdbPosition` (the same position `episodeMetadata` uses).
  ///
  /// Two cases need the fallback. Merged franchise entries number episodes continuously
  /// (S1 1..23, S2 24..47). And long-running entries — anything past IMDb's 250-episode
  /// paging cap, verified on tt0388629 — file *every* episode under season "1" with a
  /// continuous episode number, while kino.pub splits the same run into real seasons; the
  /// direct key then misses for every season past the first.
  ///
  /// Single-season titles are unaffected: `imdbPosition == episode.number`, so the fallback
  /// key equals the direct key that already missed.
  private func episodeRating(for episode: MediaEpisode, seasonNumber: Int, imdbPosition: Int) -> Double? {
    if let direct = episodeRatings[.init(season: seasonNumber, episode: episode.number)] {
      return direct
    }
    return episodeRatings[.init(season: 1, episode: imdbPosition)]
  }

  func cacheLoadedItem() {
    guard itemLoaded else { return }
    localProgressStore.register(contentID)
  }

  // MARK: - Hero display (DTO-free read path)

  /// Pure display reads for the hero; the placeholder shell carries the skeleton state before load.
  var heroDisplay: MediaHeroDisplay {
    // The franchise view shows the SELECTED season (its artwork) under the base anime name.
    let base = activeDetails ?? details ?? MediaDetails.placeholder(contentID: contentID)
    let display = base.withTrailer(effectiveTrailerURL)
    guard let franchiseBaseTitle else { return MediaHeroDisplay(details: display) }
    return MediaHeroDisplay(details: display).withTitle(franchiseBaseTitle)
  }

  /// The franchise base title ("Реинкарнация безработного") with the season/part markers stripped;
  /// nil for standalone titles.
  var franchiseBaseTitle: String? {
    guard franchiseSeasons.count > 1, let title = details?.localizedTitle else { return nil }
    var base = title.replacingOccurrences(
      of: #"(?:сезон\s*(\d+)|(\d+)\s*сезон(?:а|ов)?)"#,
      with: "",
      options: .regularExpression)
    base = base.replacingOccurrences(
      of: #"\s(?:iv|ix|v?i{1,3}|x)(?=[:\s]|$)"#,
      with: "",
      options: .regularExpression)
    base = base.replacingOccurrences(
      of: #"\s(?:season|part)\s*(\d+)(?=[:\s]|$)"#,
      with: "",
      options: .regularExpression)
    let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? title : trimmed
  }

  /// Resolves everything IMDb-backed for an Anime365 title once its id is known: the trailer
  /// video + thumbnail, the photo shelf, episode stills, principal cast/director and episode
  /// ratings. All best-effort; runs after the screen publishes (see `fetchData`). The fetches
  /// fan out concurrently; the provider caches make the on-reappear refresh cheap.
  private func resolveIMDbEnrichment(imdbID: String) async {
    resolvedIMDbID = imdbID
    extras.loadIMDbStills(imdbID: imdbID)
    async let thumbnails: Void = loadEpisodeThumbnails(imdbID: imdbID)
    async let trailer: Void = loadIMDbTrailer(imdbID: imdbID)
    async let credits: Void = loadIMDbCredits(imdbID: imdbID)
    async let ratings: Void = loadIMDbRatings(imdbID: imdbID)
    _ = await (thumbnails, trailer, credits, ratings)
  }

  private func loadIMDbTrailer(imdbID: String) async {
    guard let provider = trailerProvider, imdbTrailerURL == nil else { return }
    // Only the provider's own trailer (or nothing) so far — the IMDb video is the fallback.
    if let url = await provider.trailerURL(imdbID: imdbID) {
      imdbTrailerURL = url
      if let thumb = await provider.trailerThumbnailURL(imdbID: imdbID) {
        imdbTrailerThumbnailURL = thumb
      }
    }
  }

  private func loadIMDbCredits(imdbID: String) async {
    let credits = await creditsProvider.credits(imdbID: imdbID)
    imdbCastNames = credits.cast
    imdbDirectorNames = credits.directors
  }

  private func loadIMDbRatings(imdbID: String) async {
    // Per-episode IMDb ratings (the kino.pub flow keys off the native imdb id). The id stays a
    // string all the way to the request: `Int(imdbID)` would drop the leading zeros that
    // `tt0096697`-style tconsts need.
    guard !imdbID.isEmpty else { return }
    let fresh = (try? await episodeRatingsService.ratings(imdbID: imdbID)) ?? [:]
    // Keep whatever was already loaded (cache/earlier pass) if this fetch came back empty.
    if !fresh.isEmpty { episodeRatings = fresh }
  }

  /// Fetches IMDb episode metadata (title/runtime/still) and stores it keyed by episode number.
  private func loadEpisodeThumbnails(imdbID: String) async {
    let metadata = await episodesProvider.episodeMetadata(imdbID: imdbID)
    guard !Task.isCancelled, !metadata.isEmpty else { return }
    episodeMetadata = metadata
  }

  // MARK: - IMDb trailer fallback

  /// Providers without their own trailer (Anime365) fall back to the IMDb video when the title has
  /// an IMDb id. Best-effort: no id, no provider, or a failed fetch leaves the trailer absent.
  private func resolveTrailerFallback(for details: MediaDetails) async {
    guard details.trailerURL == nil else { return }
    // The provider's own trailer entry (Anime365 preview episode) plays through the episode
    // pipeline; IMDb still enriches images/stills/cast/ratings regardless.
    if let trailerEpisodeID = details.trailerEpisodeID, let trailerResolver,
       let url = await trailerResolver(details.contentID, trailerEpisodeID) {
      imdbTrailerURL = url
    }
    if let imdb = details.metadata.externalIDs.imdb {
      await resolveIMDbEnrichment(imdbID: imdb)
      return
    }
    // Providers without a native IMDb id (Anime365): the resolved id is cached across sessions,
    // so the romaji search runs once per title.
    if let cached = await imdbIDCache?.cachedID(for: contentID) {
      await resolveIMDbEnrichment(imdbID: cached)
      return
    }
    guard let search = imdbSearchProvider else { return }
    let terms = [details.originalTitle, details.localizedTitle]
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    guard let imdb = await search.imdbID(terms: terms, year: details.metadata.year) else { return }
    await imdbIDCache?.store(imdb, for: contentID)
    await resolveIMDbEnrichment(imdbID: imdb)
  }

  /// Fetches the franchise seasons + the merged details of each (best-effort; providers without
  /// a franchise return []). The domain provider owns all provider-specific resolution.
  private func loadFranchiseSeasons(for details: MediaDetails) async {
    guard let franchiseProvider else { return }
    let seasons = await franchiseProvider.franchise(for: details.contentID)
    Logger.app.debug("franchise seasons for \(details.contentID): \(seasons.count)")
    guard !Task.isCancelled, !seasons.isEmpty else { return }
    franchiseSeasons = seasons
    var seasonDetails: [Int: MediaDetails] = [:]
    for season in seasons {
      if let merged = await franchiseProvider.seasonDetails(contentID: details.contentID, season: season) {
        seasonDetails[season.number] = merged
      }
      if Task.isCancelled { return }
    }
    franchiseDetails = seasonDetails
  }

  /// The merged details of a franchise season (provided by the domain adapter; the merge of the
  /// season's series happens in the data layer).
  func seasonDetails(season: Int) -> MediaDetails? {
    franchiseDetails[season]
  }

  /// Route to a sibling season's details page (composition provides the provider route).
  func franchiseSeasonRoute(for season: FranchiseSeason) -> (any Hashable)? {
    guard season.contentID != contentID else { return nil }
    return franchiseSeasonRouteProvider?(season.contentID)
  }

  /// Effective trailer URL: the provider's own first, then the IMDb fallback.
  var effectiveTrailerURL: URL? {
    details?.trailerURL ?? imdbTrailerURL
  }

  /// Trailer card thumbnail: the IMDb video frame when available, else the poster.
  var trailerThumbnailURL: String? {
    (imdbTrailerThumbnailURL ?? details?.artwork.medium)?.absoluteString
  }

  /// Whether the provider exposes files for offline download. kino.pub files ride in the details;
  /// Anime365 resolves direct-download renditions per episode on demand, so its download actions
  /// are driven by the presence of a resolver rather than by the (empty) details file list.
  var canDownload: Bool {
    if downloadFileProvider != nil { return true }
    guard let details else { return false }
    if details.kind.isSeries {
      return details.seasons.contains { $0.episodes.contains { !$0.files.isEmpty } }
    }
    return details.videos.contains { !$0.files.isEmpty }
  }

  /// Hero watchlist control: series always, plus any title for providers that opt in at composition.
  var showsWatchlistButton: Bool {
    showsWatchlistForAnyKind || (details?.kind.isSeries ?? false)
  }

  // MARK: - Hero play facet

  /// Resume/continue semantics for the hero play button (route building stays here).
  private var heroPlayFacet: HeroPlayFacet {
    HeroPlayFacet(
      details: details,
      localResumeSeconds: { [weak self] season, episode in
        self?.localResumeSeconds(season: season, episode: episode) ?? 0
      },
      localContinueTarget: { [weak self] in
        self?.localSeriesContinue()
      })
  }

  /// Whether the hero play button should read "Continue" rather than "Play"/"Watch".
  var heroHasResume: Bool { heroPlayFacet.hasResume }

  /// Resume detail under "Continue": "S{n} · E{n} · {time}" for series, just time for movies.
  var heroResumeSubtitle: String? { heroPlayFacet.resumeSubtitle }

  /// What the hero play button sends to the player window: the resumed episode with its queue for
  /// series, the item itself otherwise.
  var heroPlayIntent: PlaybackIntent? {
    if heroDisplay.isSeries {
      guard let details, let target = heroPlayFacet.seriesPlayEntry,
            let playable = PlaybackItemMapping.map(
              episode: target.episode, seasonNumber: target.season.number, details: details)
      else { return nil }
      return PlaybackIntent(
        item: playable,
        episodeQueue: heroPlayFacet.orderedEpisodes.compactMap {
          PlaybackItemMapping.map(episode: $0.episode, seasonNumber: $0.season.number, details: details)
        })
    }
    return details.flatMap { PlaybackItemMapping.map(details: $0) }.map { PlaybackIntent(item: $0) }
  }

  // MARK: - Description display (DTO-free section input)

  func mediaDescriptionDisplay(
    usesSidebar: Bool,
    openSection: @escaping (MediaQuery) -> Void
  ) -> MediaDescriptionDisplay {
    guard let details else { return MediaDescriptionDisplay(plot: "", genres: []) }
    return MediaDescriptionDisplay.make(
      details: details,
      usesSidebar: usesSidebar,
      openSection: openSection,
      genreRoute: { self.genreRoute(id: $0.id, title: $0.title) })
  }

  /// Trailer playback for the player window, or nil when the item has no trailer.
  func trailerIntent() -> PlaybackIntent? {
    guard let details,
          let trailerURL = effectiveTrailerURL?.absoluteString,
          let playable = PlaybackItemMapping.map(details: details, trailerURL: trailerURL)
    else { return nil }
    return PlaybackIntent(item: playable, mode: .trailer)
  }

  /// Route to the first episode — the "play something" fallback for providers without trailers
  /// (Anime365 never has one: its API carries no trailer field and imdbId is 0 for anime).
  func firstEpisodeRoute() -> (any Hashable)? {
    guard let details, details.kind.isSeries,
          let season = details.seasons.first,
          let episode = season.episodes.first,
          let playable = PlaybackItemMapping.map(
            episode: episode, seasonNumber: season.number, details: details)
    else { return nil }
    return PlaybackIntent(item: playable, episodeQueue: [playable])
  }

  func setPreferredThreeDMode(_ mode: ThreeDMode) {
    preferredThreeDMode = mode
    preferences.setThreeDMode(mode)
  }

  // MARK: - Metadata display (DTO-free section input)

  /// Builds the metadata section's display value. Facets either push a route (non-sidebar) or
  /// deep-link into a sidebar category; the model decides using `usesSidebar`, keeping the section
  /// free of provider DTO types.
  func metadataDisplay(
    usesSidebar: Bool,
    openSection: @escaping (MediaQuery) -> Void
  ) -> MediaMetadataDisplay {
    guard let details else {
      return MediaMetadataDisplay(
        year: nil,
        yearFacet: nil,
        countries: [],
        directors: [],
        ratings: MediaMetadataDisplay.Ratings(
          kinopubScore: nil, kinopubVotes: 0, imdbScore: nil, imdbVotes: nil,
          kinopoiskScore: nil, kinopoiskVotes: nil, malScore: nil),
        isSeries: false,
        status: nil,
        totalText: nil,
        durationText: "",
        voice: nil)
    }
    return MediaMetadataDisplay.make(
      details: details,
      usesSidebar: usesSidebar,
      openSection: openSection,
      countryRoute: { self.countryRoute(id: $0.id, title: $0.title) },
      yearRoute: { self.yearRoute($0) },
      directorRoute: { self.directorRoute($0) },
      directorNames: directorNames)
  }

  func fetchData(includeSupplementary: Bool = true) {
    Task {
      // Cache-first: the screen opens instantly with the last-known state; the network refresh
      // below overwrites it.
      if let cached = detailCache?.load(contentID: contentID) {
        apply(cached)
        itemLoaded = true
      }
      do {
        let details = try await detailsLoader(contentID)
        // Publish the core screen (hero, episodes, metadata) immediately; the IMDb enrichment
        // and the franchise chain stream in afterwards — their providers cache, so re-fetches
        // and the on-reappear refresh are cheap.
        self.details = details
        itemLoaded = true
        seedVoteCounts()
        // Reconcile optimistic watched overrides against fresh server data: drop the ones the
        // server now confirms (keeps any still-in-flight toggle), so the server can drive again.
        await libraryState.reconcileWatched(
          movieItemId: details.contentID,
          serverMovieWatched: details.kind.isSeries ? nil : details.videos.first?.watched ?? false,
          episodes: details.seasons.flatMap(\.episodes).map { ($0.id, $0.watched) })
        // Seed the client library state once (bookmark folders + watchlist) so the UI reflects
        // membership instantly; optimistic toggles thereafter aren't clobbered by refetches.
        await libraryState.seedIfAbsent(
          itemId: details.contentID,
          folderIds: details.bookmarkFolderIDs,
          inWatchlist: details.isInWatchlist == true)
        if includeSupplementary {
          if let summary = MediaSummaryProjection.summary(from: details) {
            recommendations.loadRelated(for: summary)
            recommendations.loadPeopleShelves(
              for: summary,
              director: directorNames.first,
              actor: castNames.first)
          }
          extras.load(
            filmId: details.metadata.externalIDs.kinopoisk ?? 0,
            anilistID: details.metadata.externalIDs.anilist)
        }
        // Background enrichment: the IMDb-backed details and the franchise chain fill in as they
        // resolve; the screen is already interactive.
        await resolveTrailerFallback(for: details)
        await loadFranchiseSeasons(for: details)
        saveCache()
      } catch {
        errorHandler.setError(error)
      }
    }
  }

  // MARK: - Downloads

  func startDownload(request: MediaDownloadRequest) {
    guard let resolve = downloadFileProvider else {
      performDownload(request, files: request.files, chosen: request.file)
      return
    }
    // Anime365: the menu can't know the rendition until the embed is resolved — resolve the
    // direct-download list for this episode (nil = whole-item movie) on the spot.
    Task { @MainActor [weak self] in
      guard let self else { return }
      do {
        let files = try await resolve(contentID, request.episodeID)
        guard let chosen = files.first else {
          toastMessage = .warning("Nothing to download".localized)
          return
        }
        performDownload(request, files: files, chosen: chosen)
      } catch is CancellationError {
      } catch {
        toastMessage = .error("Couldn't start download".localized)
      }
    }
  }

  private func performDownload(
    _ request: MediaDownloadRequest,
    files: [PlaybackFile],
    chosen: PlaybackFile
  ) {
    let meta = DownloadMeta.make(
      id: request.mediaID,
      files: files,
      originalTitle: request.originalTitle,
      localizedTitle: request.localizedTitle,
      imageUrl: request.imageUrl,
      mediaID: request.mediaID,
      video: request.video,
      season: request.season,
      name: request.name,
      isSeries: request.isSeries,
      quality: chosen.quality)
    guard let url = URL(string: chosen.httpURL) else {
      toastMessage = .error("Couldn't start download".localized)
      return
    }
    _ = downloadManager.startDownload(url: url, withMetadata: meta)
    toastMessage = .success("Download started".localized)
  }

  /// Enqueues every episode of `season`. `quality` of nil downloads the best available per episode.
  func downloadSeason(_ season: MediaSeason, quality: String?) {
    if downloadFileProvider != nil {
      // Anime365: each episode's renditions resolve separately; queue them one by one.
      for episode in season.episodes {
        startDownload(request: MediaDownloadRequest(
          files: [],
          name: "S\(season.number)E\(episode.number)",
          localizedTitle: details?.localizedTitle ?? "",
          originalTitle: episode.title,
          imageUrl: episode.thumbnailURL?.absoluteString
            ?? details?.artwork.small?.absoluteString ?? "",
          mediaID: mediaItemId,
          video: episode.number,
          season: season.number,
          isSeries: true,
          file: MediaDownloadRequest.placeholderFile,
          contentID: contentID,
          episodeID: episode.id))
      }
      return
    }
    let count = seasonDownloadManager.downloadSeason(
      mediaId: mediaItemId,
      seriesTitle: details?.localizedTitle ?? "",
      season: season,
      quality: quality)
    toastMessage =
    count > 0
    ? .success(String(format: "%d episodes queued".localized, count))
    : .warning("Nothing to download".localized)
  }

  func toggleWatched() {
    let newState = !isMovieWatched
    Task {
      do {
        try await libraryState.setMovieWatched(itemId: contentID, value: newState)
        toastMessage = newState ? .success("Marked as watched".localized) : .info("Marked as unwatched".localized)
        // Mirror the local state to the provider's server-side status (best-effort).
        if let syncer = watchStateSyncer, let contentID = details?.contentID {
          await syncer(contentID, newState, nil, nil)
        }
      } catch is CancellationError {
        // Optimistic state already rolled back by the repository; nothing to do.
      } catch {
        errorHandler.setError(error)
      }
    }
  }

  func toggleEpisodeWatched(episode: MediaEpisode, season: Int) {
    let newState = !isEpisodeWatched(episode, season: season)
    Task {
      do {
        try await libraryState.setEpisodeWatched(
          itemId: contentID,
          episodeId: episode.id,
          video: episode.number,
          season: season,
          value: newState)
        toastMessage = newState ? .success("Marked as watched".localized) : .info("Marked as unwatched".localized)
        // Mirror the episode count to the provider's animelist (Anime365 tracks "N / total" per
        // series). The merged franchise view toggles episodes of sibling series, so the count is
        // scoped to the episode's own series, not the whole opened title.
        if let syncer = watchStateSyncer {
          let seriesDetails = franchiseDetails.first { candidate in
            candidate.value.seasons.flatMap(\.episodes).contains { $0.id == episode.id }
          }?.value ?? details
          let targetID = seriesDetails?.contentID ?? contentID
          let seasonEpisodes = seriesDetails?.seasons.flatMap { season in
            season.episodes.map { (season, $0) }
          } ?? []
          let watchedCount = seasonEpisodes.filter { isEpisodeWatched($0.1, season: $0.0.number) }.count
          await syncer(targetID, watchedCount > 0, watchedCount, seasonEpisodes.count)
        }
      } catch is CancellationError {
        // Optimistic state already rolled back by the repository; nothing to do.
      } catch {
        errorHandler.setError(error)
      }
    }
  }

  func toggleWatchlist() {
    let current = libraryState.inWatchlist(itemId: contentID) ?? (details?.isInWatchlist == true)
    let newState = !current
    Task {
      do {
        try await libraryState.setWatchlist(itemId: contentID, value: newState)
        toastMessage = newState ? .success("Added to watchlist".localized) : .info("Removed from watchlist".localized)
      } catch is CancellationError {
        // Optimistic state already rolled back by the repository; nothing to do.
      } catch {
        errorHandler.setError(error)
      }
    }
  }

  func loadBookmarkFolders() {
    // Cached once per session in the library store; no refetch on every detail-screen appearance.
    // The bookmark-folder session supports kino.pub today; Anime365 items reuse it until the
    // local-first (WorkKey-keyed) folder session lands.
    Task { await libraryState.loadBookmarkFoldersIfNeeded() }
  }

  func toggleBookmark(folderId: Int, folderTitle: String) {
    Task {
      do {
        guard let qualifiedFolderID = libraryState.bookmarkFolderID(for: folderId) else { return }
        let nowIn = try await libraryState.toggleBookmark(itemId: contentID, folderId: qualifiedFolderID)
        toastMessage =
        nowIn
        ? .success(String(format: "Saved to %@".localized, folderTitle))
        : .info(String(format: "Removed from %@".localized, folderTitle))
      } catch is CancellationError {
        // Optimistic state already rolled back by the repository; nothing to do.
      } catch {
        errorHandler.setError(error)
      }
    }
  }

  /// kino.pub gives the aggregate as `rating_votes` (total) + `rating_percentage` (% positive), not
  /// separate like/dislike counts, so derive them for the initial display. A real vote refreshes them.
  /// Also restores the user's own remembered vote so their like/dislike stays visible on revisits.
  private func seedVoteCounts() {
    myVote = libraryState.userVote(itemId: contentID).map { $0 ? .up : .down } ?? .none
    let total = details?.metadata.ratingVotes ?? 0
    guard total > 0 else { likeCount = 0; dislikeCount = 0; return }
    // kinopubRating is the percentage (0-10) / 10, so percentage = kinopubRating * 10.
    let percentage = (details?.metadata.kinopubRating ?? 0) * 10
    let positive = Int((Double(total) * percentage / 100.0).rounded())
    likeCount = min(max(positive, 0), total)
    dislikeCount = total - likeCount
  }

  func vote(up: Bool) {
    let target: UserVote = up ? .up : .down
    // kino.pub votes are permanent: you can't switch a like to a dislike (or re-cast).
    if myVote == target { return }
    if myVote != .none {
      toastMessage = .info("You've already rated this".localized)
      return
    }
    // First vote for this title: optimistic highlight + count bump, remembered locally so it persists.
    myVote = target
    if up { likeCount += 1 } else { dislikeCount += 1 }
    Task {
      do {
        let result = try await libraryState.vote(itemId: contentID, up: up)
        if result.voted {
          // Server counted it — trust its fresh totals.
          if let p = result.positive.flatMap({ Int($0) }) { likeCount = p }
          if let n = result.negative.flatMap({ Int($0) }) { dislikeCount = n }
        } else {
          // The account already voted earlier (e.g. on another device). Keep the user's choice
          // visible, but undo the optimistic bump since the server didn't count it again.
          if up { likeCount = max(0, likeCount - 1) } else { dislikeCount = max(0, dislikeCount - 1) }
        }
        toastMessage = .success(up ? "Liked".localized : "Disliked".localized)
      } catch is CancellationError {
        // The repository rolled the remembered vote back; undo the optimistic bump to match.
        myVote = .none
        if up { likeCount = max(0, likeCount - 1) } else { dislikeCount = max(0, dislikeCount - 1) }
      } catch {
        // Network failure — the repository rolled the remembered vote back; fully revert.
        myVote = .none
        if up { likeCount = max(0, likeCount - 1) } else { dislikeCount = max(0, dislikeCount - 1) }
        errorHandler.setError(error)
      }
    }
  }

  /// Create a new bookmark folder and put this item in it, then refresh the shared folder list.
  func createFolderAndAdd(named name: String) {
    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty else { return }
    Task {
      do {
        let folderID = try await libraryState.createBookmarkFolder(title: title)
        guard let qualifiedFolderID = libraryState.bookmarkFolderID(for: folderID) else { return }
        try await libraryState.setBookmark(itemId: contentID, folderId: qualifiedFolderID, isOn: true)
        toastMessage = .success(String(format: "Saved to %@".localized, title))
      } catch {
        errorHandler.setError(error)
      }
    }
  }

  // MARK: - Download menu

  /// The download menus (hero + episode long-press) built from the current details.
  private var downloadMenus: MediaDownloadMenuBuilder {
    MediaDownloadMenuBuilder(
      details: details,
      actions: MediaDownloadActions(
        downloadStatus: { [weak self] video, season in
          self?.downloadStatus(video: video, season: season) ?? .none
        },
        resolvesFilesOnDemand: downloadFileProvider != nil,
        start: { [weak self] request in
          self?.startDownload(request: request)
        },
        downloadSeason: { [weak self] season, quality in
          self?.downloadSeason(season, quality: quality)
        }))
  }

  /// Hero download menu content (consumed by the hero section's download button).
  func heroDownloadMenu() -> some View {
    downloadMenus.heroDownloadMenu()
  }

  private func downloadStatus(video: Int?, season: Int?) -> LibraryViewState.DownloadStatus {
    libraryState.downloadStatus(itemId: contentID, video: video, season: season)
  }

}
