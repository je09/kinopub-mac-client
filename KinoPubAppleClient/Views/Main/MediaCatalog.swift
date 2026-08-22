//
//  MediaCatalog.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 27.07.2023.
//

import Foundation
import KinoPubDomain
import OSLog
import KinoPubLogging
import Combine

@MainActor
class MediaCatalog: ObservableObject {

  private let authState: AuthState
  private let errorHandler: ErrorHandler
  private let clock: AppClock
  private let catalogRepository: any CatalogRepository
  private let searchRepository: any SearchRepository
  private var bag = Set<AnyCancellable>()
  private var loadGeneration = 0
  private var pagesInFlight = Set<String>()
  private var didLoadInitial = false

  @Published public var items: [MediaSummary] = MediaSummary.skeletonMock()
  /// Whether more pages exist (drives the load-more anchor).
  @Published public private(set) var hasMore = false
  /// Section kind (movie/serial/…); nil for "all"-style presets.
  @Published public var kind: MediaKind?
  /// Top-level sort control (moved out of the filter modal). Layers on top of any active filter.
  @Published public var sort: SortOption = .updated
  @Published public var query: String = ""
  /// Domain projection of the active filter; the modal's `MediaItemsFilter` is bridged at the sheet.
  @Published public var activeFilter: MediaQuery?

  var title: String {
    (kind?.catalogTitle ?? "Catalog").localized
  }

  /// Number of active filter facets (drives the toolbar filter badge).
  var activeFilterCount: Int {
    guard let filter = activeFilter else { return 0 }
    var count = 0
    if filter.genre != nil { count += 1 }
    if filter.country != nil { count += 1 }
    if filter.year != nil { count += 1 }
    if filter.period != nil { count += 1 }
    if (filter.imdbMin ?? 0) > 0 { count += 1 }
    if (filter.kinopoiskMin ?? 0) > 0 { count += 1 }
    if filter.qualityMin != nil { count += 1 }
    if filter.qualityMax != nil { count += 1 }
    if filter.requiresAC3 == true { count += 1 }
    return count
  }

  /// Whether the sort differs from the section default (drives the sort dot).
  var isSortNonDefault: Bool {
    sort != .updated
  }

  init(
    catalogRepository: any CatalogRepository,
    searchRepository: any SearchRepository,
    authState: AuthState,
    errorHandler: ErrorHandler,
    clock: AppClock,
    kind: MediaKind? = .movie,
    filter: MediaQuery? = nil
  ) {
    self.catalogRepository = catalogRepository
    self.searchRepository = searchRepository
    self.authState = authState
    self.errorHandler = errorHandler
    self.clock = clock
    self.kind = filter?.kind ?? kind
    self.activeFilter = filter
    // Seed the top-level sort from the incoming filter (e.g. a Home shelf opened via "see all"), so the
    // expanded catalog keeps the shelf's order instead of resetting to the default — fetchItems()
    // otherwise overwrites the filter's sort with this control's value.
    if let sortValue = filter?.sort, let option = SortOption(rawValue: sortValue) {
      self.sort = option
    }
    subscribe()
    // Load on creation, not via the view's `.task` (unreliable in a compact split view / nested stack).
    // `initialFetch` is idempotent (guards on `didLoadInitial`).
    Task { await initialFetch() }
  }

  func fetchItems() async {
    await fetchItems(fillBurst: 0, forceRefresh: false)
  }

  /// `fillBurst` bounds how many extra pages we auto-pull in one call to backfill the grid after a
  /// client-side facet trims a page (see below). `forceRefresh` bypasses the response cache (used by
  /// pull-to-refresh and filter/sort changes so the user always gets fresh data).
  private func fetchItems(fillBurst: Int, forceRefresh: Bool) async {
    guard authState.userState == .authorized else {
      subscribeForAuth()
      return
    }

    let generation = loadGeneration
    let offset = loadedItemCount
    let pageKey = "\(generation):\(offset)"
    guard pagesInFlight.insert(pageKey).inserted else { return }
    defer { pagesInFlight.remove(pageKey) }

    do {
      if !query.isEmpty {
        let data = try await searchRepository.search(
          query: query, field: .title, page: pageNumber(for: offset))
        guard generation == loadGeneration else { return }
        handleData(items: data.items, hasMore: data.hasMore)
        return
      }
      // Sort is a top-level control now (was inside the filter modal): always go through the
      // catalog endpoint with the chosen sort, layered on top of any active facet filter.
      let domainQuery = buildQuery(offset: offset)
      let data = try await catalogRepository.mediaSummaries(
        query: domainQuery, forceRefresh: forceRefresh)
      guard generation == loadGeneration else { return }
      handleData(items: data.items, hasMore: data.hasMore)

      // A page can shrink to a few matches once the client-side facets are applied; pull more pages
      // (bounded) so the grid isn't left empty and load-more still has an anchor item.
      if activeQueryHasClientSideFacets, fillBurst < 6, loadedItemCount < 20, data.hasMore {
        await fetchItems(fillBurst: fillBurst + 1, forceRefresh: forceRefresh)
      }
    } catch {
      guard generation == loadGeneration, !error.isCancellationError else { return }
      Logger.app.debug("fetch items error: \(error)")
      errorHandler.setError(error)
    }
  }

  private var loadedItemCount: Int {
    items.filter { !$0.isSkeleton }.count
  }

  /// kino.pub pages are 1-based with a fixed page size; the domain offset is 0-based.
  private static let pageSize = 50

  private func pageNumber(for offset: Int) -> Int? {
    offset > 0 ? (offset / Self.pageSize) + 1 : nil
  }

  /// Whether the active filter needs the client-side-only facet trimming (which can shrink a page).
  private var activeQueryHasClientSideFacets: Bool {
    guard let filter = activeFilter else { return false }
    return (filter.imdbMin ?? 0) > 0
      || (filter.kinopoiskMin ?? 0) > 0
      || filter.qualityMin != nil
      || filter.qualityMax != nil
      || filter.requiresAC3 == true
  }

  /// The domain query for the current page: the active filter (or an empty one for the section
  /// kind) with the top-level sort layered on top.
  private func buildQuery(offset: Int) -> MediaQuery {
    let base = activeFilter ?? MediaQuery(kind: kind)
    return MediaQuery(
      kind: base.kind,
      genre: base.genre,
      country: base.country,
      year: base.year,
      period: base.period,
      sort: (sort == .updated) ? nil : sort.rawValue,
      imdbMin: base.imdbMin,
      kinopoiskMin: base.kinopoiskMin,
      qualityMin: base.qualityMin,
      qualityMax: base.qualityMax,
      requiresAC3: base.requiresAC3,
      offset: offset)
  }

  /// Initial appearance load. Once the catalog already holds a page, this returns immediately,
  /// so returning from a pushed detail neither refetches (losing scroll) nor appends a page.
  @MainActor
  func initialFetch() async {
    guard !didLoadInitial else { return }
    didLoadInitial = true
    await fetchItems()
  }

  private func handleData(items incoming: [MediaSummary], hasMore: Bool) {
    if items.first(where: { $0.isSkeleton }) != nil {
      items = incoming
    } else {
      items.append(contentsOf: incoming)
    }
    self.hasMore = hasMore
  }

  func loadMoreContent(after item: MediaSummary) {
    guard hasMore, item == items.last, !item.isSkeleton else { return }
    Task {
      await fetchItems()
    }
  }

  func refresh() async {
    loadGeneration &+= 1
    pagesInFlight.removeAll()
    items = MediaSummary.skeletonMock()
    hasMore = false
    errorHandler.reset()
    Logger.app.debug("refetch items")
    await fetchItems(fillBurst: 0, forceRefresh: true)
  }

  @MainActor
  func apply(filter: MediaQuery) {
    let kindChanged = kind != filter.kind
    activeFilter = filter
    kind = filter.kind
    // A kind change is already observed by `subscribe()`; otherwise trigger the reload here.
    if !kindChanged { Task { await refresh() } }
  }

  @MainActor
  func select(kind: MediaKind) {
    guard self.kind != kind else { return }
    let filter = (activeFilter ?? MediaQuery(kind: kind))
      .replacingKind(with: kind)
    apply(filter: filter)
  }

  @MainActor
  func clearFilter() {
    guard activeFilter != nil else { return }
    activeFilter = nil
    Task { await refresh() }
  }

  private func subscribe() {
    $kind
      .dropFirst()
      .removeDuplicates()
      .sink { [weak self] _ in
        Task { await self?.refresh() }
      }.store(in: &bag)

    $sort
      .dropFirst()
      .removeDuplicates()
      .sink { [weak self] _ in
        // Sort combines with the active filter (unlike the old shortcut, which cleared it).
        Task { await self?.refresh() }
      }.store(in: &bag)

    $query
      .dropFirst()
      .removeDuplicates()
      .debounce(for: .seconds(0.5), scheduler: DispatchQueue.main)
      .sink { [weak self] _ in
        Task { await self?.refresh() }
      }.store(in: &bag)
  }

  private func subscribeForAuth() {
    authState.$userState.filter({ $0 == .authorized })
      .first()
      .removeDuplicates()
      .sink { [weak self] _ in
        Task { await self?.refresh() }
      }.store(in: &bag)
  }

}

extension MediaKind {
  /// Section title for the catalog navigation bar (presentation-only, no transport types).
  var catalogTitle: String {
    switch self {
    case .movie: return "Movie"
    case .serial: return "Serial"
    case .threeD: return "3D"
    case .concert: return "Concert"
    case .documovie: return "Documental"
    case .docuserial: return "Documental Series"
    case .tvshow: return "TV Show"
    case .anime: return "Anime"
    case .unknown: return "Catalog"
    }
  }
}
