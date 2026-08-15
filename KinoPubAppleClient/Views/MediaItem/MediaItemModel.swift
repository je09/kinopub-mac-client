//
//  MediaItemModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 2.08.2023.
//

import Foundation
import SwiftUI
import KinoPubBackend
import KinoPubData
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

  private let itemsService: VideoContentService
  private let searchRepository: any SearchRepository
  private let downloadManager: DownloadManager<DownloadMeta>
  private let errorHandler: ErrorHandler
  private let libraryState: LibraryViewState
  private let seasonDownloadManager: SeasonDownloadManager
  private let episodeRatingsService: any EpisodeRatingsService
  public let linkProvider: NavigationLinkProvider
  public let mediaItemId: Int

  @Published public var mediaItem: MediaItem = MediaItem.mock()
  /// Provider-neutral projection of the loaded item; drives DTO-free section inputs once available.
  @Published public private(set) var details: MediaDetails?
  @Published public var itemLoaded: Bool = false
  @Published public private(set) var episodeRatings: [EpisodeRatingKey: Double] = [:]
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
  public func isEpisodeWatched(_ episode: Episode, season: Int? = nil) -> Bool {
    let locallyFinished = localProgressStore.entry(
      forId: mediaItemId,
      season: season ?? episode.seasonNumber,
      episode: episode.number)?.finished == true
    return libraryState.episodeWatched(
      episodeId: episode.id,
      serverWatched: episode.isWatched || locallyFinished)
  }

  /// Effective watched state for a movie (client optimistic override first, then server data).
  public var isMovieWatched: Bool {
    libraryState.movieWatched(
      itemId: mediaItemId,
      serverWatched: mediaItem.videos?.first?.isWatched ?? false)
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
    guard let contentID = LegacyMediaIdentity.contentID(for: mediaItemId) else { return nil }
    return localProgressStore.allEntries().first { $0.id == contentID }
  }

  /// Locally recorded resume position (seconds) for a specific video/episode of this item, or 0.
  /// Movie matches by id (season nil); an episode requires an exact `(season, episode)` match.
  public func localResumeSeconds(season: Int?, episode: Int?) -> Int {
    guard let entry = localProgressStore.entry(forId: mediaItemId, season: season, episode: episode) else { return 0 }
    return Int(entry.position)
  }

  /// Local progress fraction [0,1] for a specific video/episode, or nil if nothing recorded.
  public func localProgressFraction(season: Int?, episode: Int?) -> Double? {
    localProgressStore.entry(forId: mediaItemId, season: season, episode: episode)?.progress
  }

  /// For a series with no server-side continue point yet, the (season, episode) to resume based on
  /// the local store — so the play button reads "Continue" instantly after watching, pre-refetch.
  public func localSeriesContinue() -> (season: Season, episode: Episode)? {
    guard mediaItem.isSeries, let entry = localEntry,
          let season = mediaItem.seasons?.first(where: { $0.number == entry.season }),
          let episode = season.episodes.first(where: { $0.number == entry.episode })
    else { return nil }
    return (season, episode)
  }

  /// Call when the detail screen reappears (returning from the player). Re-reads local progress for
  /// instant feedback and refetches authoritative server progress. No-op before the first load,
  /// which is handled by `fetchData()` in the view's `.task`.
  // MARK: - Episodes shelf (domain render data)

  /// Season chips for the shelf picker. Empty for movies / series without seasons.
  func episodesDisplay() -> [MediaSeasonDisplay] {
    guard mediaItem.isSeries, let seasons = mediaItem.seasons, !seasons.isEmpty else { return [] }
    return seasons.map { MediaSeasonDisplay(number: $0.number, title: $0.fixedTitle) }
  }

  /// Episode cards for one season. The model builds the DTO play route, watched toggle, and download
  /// menu so the section stays provider-type-free.
  func episodeDisplays(in seasonNumber: Int) -> [MediaEpisodeDisplay] {
    guard let season = mediaItem.seasons?.first(where: { $0.number == seasonNumber }) else { return [] }
    return season.episodes.map { episode in
      let filled = filledEpisode(episode, in: season)
      let watched = isEpisodeWatched(episode, season: season.number)
      return MediaEpisodeDisplay(
        id: LegacyMediaIdentity.episodeID(for: episode.id),
        thumbnail: episode.thumbnail,
        overline: "\("Episode".localized) \(episode.number)",
        title: episode.fixedTitle,
        duration: Double(episode.duration),
        progress: episodeProgress(episode, in: season),
        imdbRating: episodeRatings[.init(season: season.number, episode: episode.number)],
        watched: watched,
        downloadItemId: mediaItem.id,
        downloadVideo: episode.number,
        downloadSeason: season.number,
        playRoute: PlayableItemMapping.map(filled, in: mediaItem).map { playable in
          linkProvider.episodePlayer(
            for: playable,
            queue: episodeQueue.compactMap { PlayableItemMapping.map($0, in: mediaItem) })
        },
        toggleWatched: { [weak self] in
          self?.toggleEpisodeWatched(episode: episode, season: season.number)
        },
        downloadMenu: { AnyView(self.episodeDownloadMenu(seasonNumber: season.number, episodeNumber: episode.number)) },
        preview: { AnyView(self.episodePreviewContent(
          seasonNumber: season.number, episodeNumber: episode.number,
          progress: self.episodeProgress(episode, in: season))) }
      )
    }
  }

  /// The most recently watched (or in-progress) episode across all seasons — drives the initial
  /// season selection and the resume auto-scroll.
  var resumeEpisode: (season: Int, episodeID: Int)? {
    guard mediaItem.isSeries, let seasons = mediaItem.seasons else { return nil }
    var best: (season: Int, episodeID: Int)?
    for season in seasons {
      for episode in season.episodes where episode.watched > 0 || episode.watching.time > 0 {
        let candidate = (season.number, episode.id)
        if let current = best {
          if (candidate.0, candidate.1) > (current.0, current.1) { best = candidate }
        } else {
          best = candidate
        }
      }
    }
    return best
  }

  /// Key for the episode-ratings fetch task id (reruns when the visible setting or the imdb id change).
  var episodeRatingsTaskKey: Int { mediaItem.imdb ?? 0 }

  private func filledEpisode(_ episode: Episode, in season: Season) -> Episode {
    episode.seasonNumber = season.number
    episode.mediaId = season.mediaId ?? mediaItem.id
    episode.mediaTitle = mediaItem.localizedTitle
    return episode
  }

  private var episodeQueue: [Episode] {
    mediaItem.orderedEpisodes.map { filledEpisode($0.episode, in: $0.season) }
  }

  private func episodeProgress(_ episode: Episode, in season: Season) -> Double? {
    if isEpisodeWatched(episode, season: season.number) { return 1.0 }
    let serverProgress = episode.watching.time > 0 ? episode.watchProgress.fraction : nil
    let localProgress = localProgressFraction(season: season.number, episode: episode.number)
    guard let best = [serverProgress, localProgress].compactMap({ $0 }).max() else { return nil }
    return min(max(best, 0.02), 1.0)
  }

  func refreshOnReappear() {
    guard itemLoaded else { return }
    localProgressTick &+= 1
    fetchData(includeSupplementary: false)
  }

  /// Actor names parsed from the comma-separated `cast` field (trimmed, non-empty).
  public var castNames: [String] {
    mediaItem.cast
      .split(separator: ",")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  /// Director names parsed from the comma-separated `director` field.
  public var directorNames: [String] {
    mediaItem.director
      .split(separator: ",")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  /// The content type to use for facet filters opened from this item, so a
  /// serial's genre opens serials and a movie's opens movies.
  private var facetContentType: MediaType {
    MediaType(rawValue: mediaItem.type) ?? .movie
  }

  private func facetFilter(genres: [Int] = [], countries: [Int] = [], year: String? = nil) -> MediaItemsFilter {
    MediaItemsFilter(
      contentType: facetContentType,
      genres: genres,
      countries: countries,
      year: year,
      age: nil,
      sort: nil)
  }

  // MARK: - Facet filters (for deep-linking into the section)

  func genreFilter(id: Int) -> MediaItemsFilter { facetFilter(genres: [id]) }
  func countryFilter(id: Int) -> MediaItemsFilter { facetFilter(countries: [id]) }
  func yearFilter(_ year: Int) -> MediaItemsFilter { facetFilter(year: "\(year)") }

  // MARK: - Tappable metadata routes

  /// Route to a catalog filtered by a single genre.
  func genreRoute(id: Int, title: String) -> (any Hashable)? {
    linkProvider.filteredCatalog(filter: facetFilter(genres: [id]), title: title)
  }

  /// Route to a catalog filtered by a single country.
  func countryRoute(id: Int, title: String) -> (any Hashable)? {
    linkProvider.filteredCatalog(filter: facetFilter(countries: [id]), title: title)
  }

  /// Route to a catalog filtered by a single year.
  func yearRoute(_ year: Int) -> (any Hashable)? {
    linkProvider.filteredCatalog(filter: facetFilter(year: "\(year)"), title: "\(year)")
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
    itemsService: VideoContentService,
    searchRepository: any SearchRepository,
    downloadManager: DownloadManager<DownloadMeta>,
    linkProvider: NavigationLinkProvider,
    errorHandler: ErrorHandler,
    libraryState: LibraryViewState,
    localProgressStore: LocalWatchProgressStore,
    seasonDownloadManager: SeasonDownloadManager,
    episodeRatingsService: any EpisodeRatingsService,
    extrasService: any MediaExtrasProviding,
    preferences: any UserPreferences
  ) {
    self.itemsService = itemsService
    self.searchRepository = searchRepository
    self.mediaItemId = mediaItemId
    self.linkProvider = linkProvider
    self.errorHandler = errorHandler
    self.downloadManager = downloadManager
    self.libraryState = libraryState
    self.localProgressStore = localProgressStore
    self.seasonDownloadManager = seasonDownloadManager
    self.episodeRatingsService = episodeRatingsService
    self.recommendations = MediaRecommendationsLoader(
      searchRepository: searchRepository,
      errorHandler: errorHandler)
    self.extras = MediaExtrasLoader(extrasService: extrasService)
    self.preferences = preferences
    self.preferredThreeDMode = preferences.threeDMode
  }

  func setEpisodeRatingsVisible(_ visible: Bool) {
    guard visible, let imdbID = mediaItem.imdb else {
      episodeRatings = [:]
      return
    }
    Task {
      episodeRatings = (try? await episodeRatingsService.ratings(imdbID: imdbID)) ?? [:]
    }
  }

  func cacheLoadedItem() {
    guard itemLoaded else { return }
    localProgressStore.cacheItem(mediaItem)
  }

  // MARK: - Hero display (DTO-free read path)

  /// Pure display reads for the hero. Uses the Domain projection when loaded; falls back to the
  /// mapper over the current DTO (skeleton/preview) so the section never sees provider DTOs.
  var heroDisplay: MediaHeroDisplay {
    MediaHeroDisplay(details: details ?? MediaDisplayFallbacks.details(from: mediaItem))
  }

  // MARK: - Hero play facet (transport DTOs stay inside the model)

  /// Whether the hero play button should read "Continue" rather than "Play"/"Watch".
  var heroHasResume: Bool {
    if heroDisplay.isSeries { return heroContinueTarget != nil }
    let serverTime = heroDisplay.firstVideoWatchingTime
    let localTime = localResumeSeconds(season: nil, episode: heroDisplay.firstVideoNumber)
    return serverTime > 0 || localTime > 0
  }

  /// Route pushed by the hero play button: the episode player for series, the plain player otherwise.
  var heroPlayRoute: (any Hashable)? {
    if heroDisplay.isSeries, let episode = heroSeriesPlayEpisode {
      guard let playable = PlayableItemMapping.map(episode, in: mediaItem) else { return nil }
      return linkProvider.episodePlayer(
        for: playable,
        queue: heroEpisodeQueue.compactMap { PlayableItemMapping.map($0, in: mediaItem) })
    }
    return PlayableItemMapping.map(mediaItem).map { linkProvider.player(for: $0) }
  }

  /// Resume detail under "Continue": "S{n} · E{n} · {time}" for series, just time for movies.
  var heroResumeSubtitle: String? {
    guard heroHasResume else { return nil }
    if heroDisplay.isSeries, let target = heroContinueTarget {
      let base = "S\(target.season.number) · E\(target.episode.number)"
      let time = max(
        target.episode.watching.time,
        localResumeSeconds(season: target.season.number, episode: target.episode.number))
      return time > 0 ? "\(base) · \(Self.heroResumeTime(time))" : base
    }
    let time = max(
      heroDisplay.firstVideoWatchingTime,
      localResumeSeconds(season: nil, episode: heroDisplay.firstVideoNumber))
    return time > 0 ? Self.heroResumeTime(time) : nil
  }

  private static func heroResumeTime(_ seconds: Int) -> String {
    let duration = Swift.Duration.seconds(seconds)
    return seconds >= 3600
      ? duration.formatted(.time(pattern: .hourMinuteSecond(padHourToLength: 2)))
      : duration.formatted(.time(pattern: .minuteSecond(padMinuteToLength: 2)))
  }

  /// The episode to start for a series: the continue target if any, else the first playable.
  private var heroSeriesPlayEpisode: Episode? {
    if let target = heroContinueTarget {
      return filledEpisode(target.episode, in: target.season)
    }
    guard let season = mediaItem.seasons?.first,
          let episode = season.episodes.first
    else { return nil }
    return filledEpisode(episode, in: season)
  }

  /// Every episode in playback order, with the parent metadata needed for watch sync.
  private var heroEpisodeQueue: [Episode] {
    mediaItem.orderedEpisodes.map { filledEpisode($0.episode, in: $0.season) }
  }

  /// Continue target shared with the Home shelf; falls back to the local store so a just-watched
  /// episode resumes instantly, before the server refetch lands.
  private var heroContinueTarget: (season: Season, episode: Episode)? {
    mediaItem.continueEpisode() ?? localSeriesContinue()
  }

  // MARK: - Description display (DTO-free section input)

  func mediaDescriptionDisplay(
    usesSidebar: Bool,
    openSection: @escaping (MediaItemsFilter) -> Void
  ) -> MediaDescriptionDisplay {
    let genreFacets = mediaItem.genres.enumerated().compactMap {
      (index: Int, genre) -> MediaDescriptionDisplay.Facet? in
      let title = genre.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      guard !title.isEmpty else { return nil }
      let action: (() -> Void)?
      if usesSidebar {
        let filter = self.genreFilter(id: genre.id)
        action = { openSection(filter) }
      } else {
        action = nil
      }
      return MediaDescriptionDisplay.Facet(
        id: index,
        title: title,
        route: usesSidebar ? nil : genreRoute(id: genre.id, title: title),
        action: action)
    }
    return MediaDescriptionDisplay(
      plot: mediaItem.plot,
      genres: genreFacets)
  }

  /// Route to the trailer player, or nil when the item has no trailer.
  func trailerRoute() -> (any Hashable)? {
    guard let value = mediaItem.trailer?.url, !value.isEmpty,
          let playable = PlayableItemMapping.map(mediaItem)
    else { return nil }
    return linkProvider.trailerPlayer(for: playable)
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
    openSection: @escaping (MediaItemsFilter) -> Void
  ) -> MediaMetadataDisplay {
    func facet(
      id: Int,
      title: String,
      filter: MediaItemsFilter?,
      route: (any Hashable)?
    ) -> MediaMetadataDisplay.Facet? {
      let action: (() -> Void)?
      if usesSidebar, let filter {
        action = { openSection(filter) }
      } else {
        action = nil
      }
      return MediaMetadataDisplay.Facet(
        id: id,
        title: title,
        route: usesSidebar ? nil : route,
        action: action)
    }

    let year = mediaItem.year > 0 ? mediaItem.year : nil
    let yearFacet = year.flatMap {
      facet(id: $0, title: "\($0)", filter: yearFilter($0), route: yearRoute($0))
    }
    let countryFacets = mediaItem.countries.enumerated().compactMap { index, country in
      facet(
        id: index,
        title: country.title,
        filter: countryFilter(id: country.id),
        route: countryRoute(id: country.id, title: country.title))
    }
    let directorFacets = directorNames.enumerated().compactMap { index, name in
      facet(id: index, title: name, filter: nil, route: directorRoute(name))
    }

    let totalText: String?
    if mediaItem.isSeries, let seasons = mediaItem.seasons, !seasons.isEmpty {
      let episodes = seasons.reduce(0) { $0 + $1.episodes.count }
      totalText = "\(seasons.count) \("seasons".localized), \(episodes) \("episodes".localized)"
    } else {
      totalText = nil
    }

    return MediaMetadataDisplay(
      year: year,
      yearFacet: yearFacet,
      countries: countryFacets,
      directors: directorFacets,
      ratings: MediaMetadataDisplay.Ratings(
        kinopubScore: mediaItem.ratingPercentage > 0 ? mediaItem.ratingPercentage / 10.0 : nil,
        kinopubVotes: mediaItem.ratingVotes,
        imdbScore: mediaItem.imdbRating,
        imdbVotes: mediaItem.imdbVotes,
        kinopoiskScore: mediaItem.kinopoiskRating,
        kinopoiskVotes: mediaItem.kinopoiskVotes),
      isSeries: mediaItem.isSeries,
      status: mediaItem.isSeries ? (mediaItem.finished ? "Finished".localized : "Ongoing".localized) : nil,
      totalText: totalText,
      durationText: Self.metadataDurationText(
        average: mediaItem.duration.average,
        total: mediaItem.duration.total),
      voice: mediaItem.voice?.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  private static func metadataDurationText(average: Double, total: Double) -> String {
    var parts: [String] = []
    if average > 0 {
      let minutes = Int(average / 60)
      let clock = Self.metadataClock(average)
      parts.append("≈ \(clock) (\(minutes) \("min".localized))")
    }
    if total > 0 {
      parts.append("\("total".localized): \(Self.metadataAbbreviated(total))")
    }
    return parts.joined(separator: ", ")
  }

  private static func metadataClock(_ seconds: Double) -> String {
    Swift.Duration.seconds(seconds).formatted(
      .time(pattern: .hourMinuteSecond(padHourToLength: 2)))
  }

  private static func metadataAbbreviated(_ seconds: Double) -> String {
    Swift.Duration.seconds(seconds).formatted(
      .units(allowed: [.days, .hours, .minutes], width: .abbreviated))
  }

  func fetchData(includeSupplementary: Bool = true) {
    Task {
      do {
        mediaItem = try await itemsService.fetchDetails(for: "\(mediaItemId)").item
        details = KinoPubMediaMapper.mapDetails(mediaItem)
        let mediaId = mediaItem.id
        mediaItem.seasons = mediaItem.seasons?.map({
          $0.mediaId = mediaId; return $0
        })
        itemLoaded = true
        seedVoteCounts()
        // Reconcile optimistic watched overrides against fresh server data: drop the ones the
        // server now confirms (keeps any still-in-flight toggle), so the server can drive again.
        await libraryState.reconcileWatched(
          movieItemId: mediaId,
          serverMovieWatched: mediaItem.isSeries ? nil : mediaItem.videos?.first?.isWatched ?? false,
          episodes: mediaItem.orderedEpisodes.map { (id: $0.episode.id, watched: $0.episode.isWatched) })
        // Seed the client library state once (bookmark folders + watchlist) so the UI reflects
        // membership instantly; optimistic toggles thereafter aren't clobbered by refetches.
        await libraryState.seedIfAbsent(
          itemId: mediaId,
          folderIds: mediaItem.bookmarks?.map { $0.id } ?? [],
          inWatchlist: mediaItem.inWatchlist == true)
        if includeSupplementary {
          if let summary = MediaSummaryMapper.map(mediaItem) {
            recommendations.loadRelated(for: summary)
            recommendations.loadPeopleShelves(
              for: summary,
              director: directorNames.first,
              actor: castNames.first)
          }
          extras.load(filmId: mediaItem.kinopoisk ?? 0)
        }
      } catch {
        errorHandler.setError(error)
      }
    }
  }

  func startDownload(item: DownloadableMediaItem, file: FileInfo) {
    let meta = DownloadMeta.make(
      id: item.mediaItem.id,
      files: item.files.map(PlayableItemMapping.mapFile),
      originalTitle: item.mediaItem.originalTitle,
      localizedTitle: item.mediaItem.localizedTitle,
      imageUrl: item.mediaItem.posters.small,
      mediaID: item.watchingMetadata.id,
      video: item.watchingMetadata.video,
      season: item.watchingMetadata.season,
      name: item.name,
      isSeries: item.mediaItem.isSeries,
      quality: file.quality)
    guard let url = URL(string: file.url.http) else {
      toastMessage = .error("Couldn't start download".localized)
      return
    }
    _ = downloadManager.startDownload(url: url, withMetadata: meta)
    toastMessage = .success("Download started".localized)
  }

  /// Enqueues every episode of `season`. `quality` of nil downloads the best available per episode.
  func downloadSeason(_ season: Season, quality: String?) {
    let count = seasonDownloadManager.downloadSeason(
      mediaId: mediaItem.id,
      seriesTitle: mediaItem.localizedTitle,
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
        try await libraryState.setMovieWatched(itemId: mediaItemId, value: newState)
        toastMessage = newState ? .success("Marked as watched".localized) : .info("Marked as unwatched".localized)
      } catch is CancellationError {
        // Optimistic state already rolled back by the repository; nothing to do.
      } catch {
        errorHandler.setError(error)
      }
    }
  }

  func toggleEpisodeWatched(episode: Episode, season: Int) {
    let newState = !isEpisodeWatched(episode)
    Task {
      do {
        try await libraryState.setEpisodeWatched(
          itemId: mediaItemId,
          episodeId: episode.id,
          video: episode.number,
          season: season,
          value: newState)
        toastMessage = newState ? .success("Marked as watched".localized) : .info("Marked as unwatched".localized)
      } catch is CancellationError {
        // Optimistic state already rolled back by the repository; nothing to do.
      } catch {
        errorHandler.setError(error)
      }
    }
  }

  func toggleWatchlist() {
    let current = libraryState.inWatchlist(itemId: mediaItemId) ?? (mediaItem.inWatchlist == true)
    let newState = !current
    Task {
      do {
        try await libraryState.setWatchlist(itemId: mediaItemId, value: newState)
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
    Task { await libraryState.loadBookmarkFoldersIfNeeded() }
  }

  func toggleBookmark(folderId: Int, folderTitle: String) {
    Task {
      do {
        let nowIn = try await libraryState.toggleBookmark(itemId: mediaItemId, folderId: folderId)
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
    myVote = libraryState.userVote(itemId: mediaItemId).map { $0 ? .up : .down } ?? .none
    let total = mediaItem.ratingVotes
    guard total > 0 else { likeCount = 0; dislikeCount = 0; return }
    let positive = Int((Double(total) * mediaItem.ratingPercentage / 100.0).rounded())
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
        let result = try await libraryState.vote(itemId: mediaItemId, up: up)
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
        let folderId = try await libraryState.createBookmarkFolder(title: title)
        try await libraryState.setBookmark(itemId: mediaItemId, folderId: folderId, isOn: true)
        toastMessage = .success(String(format: "Saved to %@".localized, title))
      } catch {
        errorHandler.setError(error)
      }
    }
  }

  // MARK: - Download menu (transport DTOs stay inside the model)

  /// Long-press download submenu for one episode.
  func episodeDownloadMenu(seasonNumber: Int, episodeNumber: Int) -> some View {
    guard let season = mediaItem.seasons?.first(where: { $0.number == seasonNumber }),
          let episode = season.episodes.first(where: { $0.number == episodeNumber })
    else { return AnyView(EmptyView()) }
    return AnyView(Self.episodeDownloadMenu(episode, in: season, model: self))
  }

  /// Long-press preview card for one episode.
  func episodePreviewContent(seasonNumber: Int, episodeNumber: Int, progress: Double?) -> some View {
    guard let season = mediaItem.seasons?.first(where: { $0.number == seasonNumber }),
          let episode = season.episodes.first(where: { $0.number == episodeNumber })
    else { return AnyView(EmptyView()) }
    return AnyView(
      EpisodeCard(
        imageURL: episode.thumbnail,
        overline: "\(("Episode".localized)) \(episode.number)",
        title: episode.fixedTitle,
        footnote: Swift.Duration.seconds(max(episode.duration, 60)).formatted(
          .units(allowed: [.minutes], width: .abbreviated)),
        progress: progress
      )
      .padding(14)
      .background(Color.KinoPub.background))
  }

  /// Hero download menu: per-season episode lists with per-quality choices for series, plain
  /// quality buttons for movies.
  func heroDownloadMenu() -> some View {
    if mediaItem.isSeries, let seasons = mediaItem.seasons, !seasons.isEmpty {
      return AnyView(
        ForEach(seasons, id: \.number) { season in
          Menu("\(("Season".localized)) \(season.number)") {
            Self.seasonDownloadMenu(season, model: self)
            ForEach(season.episodes, id: \.id) { episode in
              Self.episodeDownloadSubmenu(episode, in: season, model: self)
            }
          }
        })
    }
    return AnyView(
      Group {
        switch downloadStatus(video: nil, season: nil) {
        case .downloaded:
          Label("Downloaded".localized, systemImage: "checkmark.circle.fill")
        case .downloading:
          Label("Downloading…".localized, systemImage: "arrow.down.circle")
        case .none:
          Self.qualityButtons(for: Self.movieDownloadable(model: self), model: self)
        }
      })
  }

  private func downloadStatus(video: Int?, season: Int?) -> LibraryViewState.DownloadStatus {
    libraryState.downloadStatus(itemId: mediaItem.id, video: video, season: season) ?? .none
  }

  private static func episodeDownloadSubmenu(_ episode: Episode, in season: Season, model: MediaItemModel) -> some View {
    let title = Self.episodeMenuTitle(episode, in: season)
    switch model.downloadStatus(video: episode.number, season: season.number) {
    case .downloaded:
      return AnyView(Label(title, systemImage: "checkmark.circle.fill"))
    case .downloading:
      return AnyView(Label(title, systemImage: "arrow.down.circle"))
    case .none:
      return AnyView(Menu(title) {
        Self.qualityButtons(for: Self.episodeDownloadable(episode, in: season, model: model), model: model)
      })
    }
  }

  private static func episodeMenuTitle(_ episode: Episode, in season: Season) -> String {
    let code = "S\(season.number)E\(episode.number)"
    let name = episode.title.trimmingCharacters(in: .whitespaces)
    return name.isEmpty ? code : "\(code) · \(name)"
  }

  private static func seasonDownloadMenu(_ season: Season, model: MediaItemModel) -> some View {
    let qualities = SeasonDownloadManager.availableQualities(in: season)
    return Menu {
      Button("Best quality".localized) {
        model.downloadSeason(season, quality: nil)
      }
      ForEach(qualities, id: \.self) { quality in
        Button(quality) {
          model.downloadSeason(season, quality: quality)
        }
      }
    } label: {
      Label("Download whole season".localized, systemImage: "square.and.arrow.down.on.square")
    }
  }

  private static func movieDownloadable(model: MediaItemModel) -> DownloadableMediaItem {
    DownloadableMediaItem(
      name: model.mediaItem.title,
      files: model.mediaItem.files,
      mediaItem: model.mediaItem,
      watchingMetadata: WatchingMetadata(id: model.mediaItem.id, video: nil, season: nil))
  }

  private static func episodeDownloadable(_ episode: Episode, in season: Season, model: MediaItemModel) -> DownloadableMediaItem {
    DownloadableMediaItem(
      name: "S\(season.number)E\(episode.number)",
      files: episode.files,
      mediaItem: model.mediaItem,
      watchingMetadata: WatchingMetadata(id: episode.id, video: episode.number, season: season.number))
  }

  private static func qualityButtons(for item: DownloadableMediaItem, model: MediaItemModel) -> some View {
    ForEach(item.files.dedupedByQuality) { file in
      Button(file.quality) {
        model.startDownload(item: item, file: file)
      }
    }
  }

  private static func episodeDownloadMenu(_ episode: Episode, in season: Season, model: MediaItemModel) -> some View {
    switch model.downloadStatus(video: episode.number, season: season.number) {
    case .downloaded:
      return AnyView(Label("Downloaded".localized, systemImage: "checkmark.circle.fill"))
    case .downloading:
      return AnyView(Label("Downloading…".localized, systemImage: "arrow.down.circle"))
    case .none:
      return AnyView(Menu {
        Self.qualityButtons(for: Self.episodeDownloadable(episode, in: season, model: model), model: model)
      } label: {
        Label("Download".localized, systemImage: "arrow.down.circle")
      })
    }
  }

}
