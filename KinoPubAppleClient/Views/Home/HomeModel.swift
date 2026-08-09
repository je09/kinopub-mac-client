//
//  HomeModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation
import KinoPubBackend
import OSLog
import KinoPubLogging
import Combine

@MainActor
class HomeModel: ObservableObject {
  
  struct Shelf: Identifiable {
    let id = UUID()
    let title: String
    let items: [MediaItem]
    let ranked: Bool
    /// The catalog filter this shelf represents, so its header can open the full list.
    var filter: MediaItemsFilter? = nil
  }
  
  /// Definition of a Home shelf (matches the kino.pub web sections).
  private struct ShelfSpec {
    let title: String
    let type: MediaType
    let sort: String
    let period: String?
    
    var filter: MediaItemsFilter {
      var f = MediaItemsFilter(contentType: type, genres: [], countries: [], year: nil, age: nil, sort: sort)
      f.period = period
      return f
    }
  }
  
  // Mirrors the kino.pub web home sections (type + order + period). Web order → API sort:
  // views → views-, added → created-, watchers → watchers-. `period` is sent server-side
  // (see FilterItemsRequest); "Популярные фильмы" = most viewed this month.
  private static let shelfSpecs: [ShelfSpec] = [
    ShelfSpec(title: "Popular Movies", type: .movie, sort: "views-", period: "month"),
    ShelfSpec(title: "New Movies", type: .movie, sort: "created-", period: nil),
    ShelfSpec(title: "Popular Series", type: .serial, sort: "watchers-", period: nil),
    ShelfSpec(title: "New Series", type: .serial, sort: "created-", period: nil),
    ShelfSpec(title: "New Concerts", type: .concert, sort: "created-", period: nil),
    ShelfSpec(title: "New in 3D", type: .threeD, sort: "created-", period: nil),
    ShelfSpec(title: "New Documentary Movies", type: .documovie, sort: "created-", period: nil),
    ShelfSpec(title: "New Documentary Series", type: .docuserial, sort: "created-", period: nil),
    ShelfSpec(title: "New TV Shows", type: .tvshow, sort: "created-", period: nil),
  ]
  
  /// A "Continue Watching" entry enriched with resume progress and, for series,
  /// the last episode the user was watching.
  struct ContinueItem: Identifiable {
    let id: Int
    let item: MediaItem
    /// Resume progress for the movie / last-watched episode (nil for live or unstarted).
    let watch: WatchProgress?
    let subtitle: String?
    
    /// Fraction for the progress bar — nil (no bar) until the title is actually started.
    var progress: Double? {
      guard let watch, watch.state != .unwatched else { return nil }
      return watch.fraction
    }
    /// Watched to (or past) the credits — surfaced on the card so a finished title reads as "watched"
    /// instead of still inviting you to continue.
    var finished: Bool { watch?.isFinished ?? false }
  }
  
  private let authState: AuthState
  private let errorHandler: ErrorHandler
  private let itemsService: VideoContentService
  private let localProgressStore: LocalWatchProgressStore
  private let clock: AppClock
  private var bag = Set<AnyCancellable>()
  
  @Published public var shelves: [Shelf] = HomeModel.skeletonShelves()
  @Published public var featured: [MediaItem] = []
  @Published public var continueWatching: [ContinueItem] = []
  /// True until the Continue Watching row has resolved, so the UI can reserve its space.
  @Published public var continueWatchingLoading: Bool = true
  /// Whether the real shelves have been fetched. `shelves` starts as skeleton placeholders (so
  /// it's never empty), so we can't gate the one-time load on `shelves.isEmpty`.
  private var didLoadShelves = false
  private var lastContinueWatchingRefresh: Date?
  private var isFetchingData = false
  private var loadTask: Task<Void, Never>?
  private var featuredTask: Task<Void, Never>?
  
  init(
    itemsService: VideoContentService,
    localProgressStore: LocalWatchProgressStore,
    authState: AuthState,
    errorHandler: ErrorHandler,
    clock: AppClock
  ) {
    self.itemsService = itemsService
    self.localProgressStore = localProgressStore
    self.authState = authState
    self.errorHandler = errorHandler
    self.clock = clock
    loadTask = Task { await fetchData() }
  }

  deinit {
    loadTask?.cancel()
    featuredTask?.cancel()
  }
  
  func fetchData(forceRefresh: Bool = false) async {
    guard !isFetchingData else { return }
    guard authState.userState == .authorized else {
      subscribeForAuth()
      return
    }
    
    isFetchingData = true
    defer { isFetchingData = false }
    
    let historyEntries = (try? await itemsService.fetchHistory(page: nil).history) ?? []
    
    // Build the shelves from the kino.pub web sections (each with its own order/period),
    // fetched in parallel. A failed shelf is simply dropped rather than failing the screen.
    // Only build them once: returning from a pushed detail must not rebuild the list (which
    // would reset the scroll position). Pull-to-refresh goes through `refresh()` instead.
    if !didLoadShelves {
      let popularItems =
        (try? await itemsService.fetch(
          shortcut: .popular,
          contentType: .movie,
          page: nil,
          forceRefresh: forceRefresh))?.items ?? []
      var loaded: [Shelf] = []
      for spec in HomeModel.shelfSpecs {
        let items =
          (try? await itemsService.filter(
            filter: spec.filter,
            page: nil,
            forceRefresh: forceRefresh))?.items ?? []
        if !items.isEmpty {
          loaded.append(
            Shelf(
              title: spec.title.localized,
              items: items,
              ranked: spec.title.hasPrefix("Popular"),
              filter: spec.filter))
        }
      }
      
      // Only commit (and stop reloading) once something actually came back, so a transient
      // failure keeps the skeletons and retries on the next appearance instead of sticking empty.
      if !loaded.isEmpty {
        didLoadShelves = true
        shelves = loaded
        
        // Fall back to loaded shelves only if the dedicated website feed is unavailable.
        let fallbackItems = loaded.flatMap(\.items)
        var heroSeen = Set<Int>()
        let featuredItems = (popularItems.isEmpty ? fallbackItems : popularItems)
          .filter { heroSeen.insert($0.id).inserted }
          .prefix(6)
          .map { $0 }
        featured = featuredItems
        // Catalog rows frequently omit the playable trailer URL. Enrich this small hero set from
        // item details so Home can show real muted Apple TV-style previews without a large fan-out.
        featuredTask?.cancel()
        featuredTask = Task { await loadFeaturedPreviews(for: featuredItems) }
      }
    }
    
    // Deduplicate by id (a series shows up once), keeping the most-recent occurrence and its
    // real "last watched" timestamp so we can order against locally-tracked items below.
    var seen = Set<Int>()
    let uniqueHistory: [(item: MediaItem, watchedAt: TimeInterval)] = historyEntries.compactMap { entry in
      guard seen.insert(entry.item.id).inserted else { return nil }
      return (entry.item, entry.lastSeen ?? entry.time ?? entry.firstSeen ?? 0)
    }
    let candidates = Array(uniqueHistory.prefix(10))
    
    // Enrich each entry with its watch progress + last-watched episode (details carry the
    // per-episode watching positions that the history list does not), keeping the timestamp.
    var enriched: [(item: ContinueItem, watchedAt: TimeInterval)] = []
    for candidate in candidates {
      let full =
        (try? await itemsService.fetchDetails(for: "\(candidate.item.id)").item) ?? candidate.item
      enriched.append((Self.continueItem(from: full), candidate.watchedAt))
    }
    
    // Locally-started titles (> 10s) the backend doesn't list yet, with their own update time.
    let backendIds = Set(enriched.map { $0.item.id })
    let localOnly: [(item: ContinueItem, watchedAt: TimeInterval)] = localProgressStore.allEntries()
      .filter { !backendIds.contains($0.id) }
      .map { entry in
        let subtitle: String?
        if let season = entry.season, let episode = entry.episode {
          subtitle = "S\(season) · E\(episode)"
        } else {
          subtitle = entry.item.duration.totalFormatted
        }
        let watch = WatchProgress(position: entry.position, duration: entry.duration)
        let item = ContinueItem(id: entry.id, item: entry.item, watch: watch, subtitle: subtitle)
        return (item, entry.updatedAt)
      }
    
    // Single list ordered by real recency (newest first) across both sources, so Continue Watching
    // matches what History shows instead of always floating local items to the front.
    // Drop finished titles (watched to the credits) — a movie at its end / a fully-watched series
    // shouldn't sit in Continue Watching inviting you to resume (Netflix-style).
    continueWatching = (enriched + localOnly)
      .filter { !$0.item.finished }
      .sorted { $0.watchedAt > $1.watchedAt }
      .map { $0.item }
    continueWatchingLoading = false
    lastContinueWatchingRefresh = clock.now()
  }
  
  /// Refresh mutable Home data after returning to this cached sidebar screen, without repeatedly
  /// rebuilding the catalog shelves during quick navigation.
  private func loadFeaturedPreviews(for items: [MediaItem]) async {
    var enriched: [MediaItem] = []
    for item in items {
      guard !Task.isCancelled else { return }
      enriched.append((try? await itemsService.fetchDetails(for: "\(item.id)").item) ?? item)
    }
    guard featured.map(\.id) == items.map(\.id) else { return }
    featured = enriched
  }
  
  func refreshContinueWatchingIfStale() async {
    guard didLoadShelves,
          lastContinueWatchingRefresh.map({ clock.now().timeIntervalSince($0) >= 30 }) ?? true
    else { return }
    continueWatchingLoading = true
    await fetchData()
  }
  
  @Sendable @MainActor
  func refresh() async {
    guard !isFetchingData else { return }
    didLoadShelves = false
    shelves = Self.skeletonShelves()
    featured = []
    continueWatchingLoading = true
    await fetchData(forceRefresh: true)
  }
  
  /// Builds a Continue Watching entry from a fully-loaded media item. Series use the same
  /// `MediaItem.continueEpisode()` logic as the detail page so the two stay in sync (DRY).
  private static func continueItem(from item: MediaItem) -> ContinueItem {
    if item.isSeries, let target = item.continueEpisode() ?? item.orderedEpisodes.last {
      let episode = target.episode
      let watch = WatchProgress(position: Double(episode.watching.time), duration: Double(episode.duration))
      return ContinueItem(
        id: item.id, item: item, watch: watch,
        subtitle: "S\(target.season.number) · E\(episode.number)")
    }
    if let video = item.videos?.first {
      let watch = WatchProgress(position: Double(video.watching.time), duration: Double(video.duration))
      return ContinueItem(id: item.id, item: item, watch: watch, subtitle: item.duration.totalFormatted)
    }
    return ContinueItem(id: item.id, item: item, watch: nil, subtitle: item.duration.totalFormatted)
  }
  
  private static func skeletonShelves() -> [Shelf] {
    [
      Shelf(title: "Popular Movies".localized, items: MediaItem.skeletonMock(), ranked: true),
      Shelf(title: "Popular Series".localized, items: MediaItem.skeletonMock(), ranked: true),
      Shelf(title: "New Movies".localized, items: MediaItem.skeletonMock(), ranked: false),
    ]
  }
  
  private func subscribeForAuth() {
    authState.$userState.filter({ $0 == .authorized }).first().sink { [weak self] _ in
      Task {
        await self?.fetchData()
      }
    }.store(in: &bag)
  }
  
}
