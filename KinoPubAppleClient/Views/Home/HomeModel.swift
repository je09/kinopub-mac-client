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
  
  /// Home deliberately keeps only the two fresh-content shelves. Their newest API page is then
  /// ordered by the user's preferred external rating without turning Home into a global top chart.
  private struct ShelfSpec {
    let title: String
    let type: MediaType

    var filter: MediaItemsFilter {
      MediaItemsFilter(
        contentType: type, genres: [], countries: [], year: nil, age: nil, sort: "created-")
    }
  }

  private static let shelfSpecs = [
    ShelfSpec(title: "New Movies", type: .movie),
    ShelfSpec(title: "New Series", type: .serial)
  ]
  
  private let authState: AuthState
  private let errorHandler: ErrorHandler
  private let itemsService: VideoContentService
  private let newEpisodesProvider: NewEpisodesProvider
  private let settings: HomeBrowseSettings
  private var bag = Set<AnyCancellable>()
  private var freshItems: [MediaType: [MediaItem]] = [:]
  
  @Published public var shelves: [Shelf] = HomeModel.skeletonShelves()
  @Published public var featured: [MediaItem] = []
  /// Whether the real shelves have been fetched. `shelves` starts as skeleton placeholders (so
  /// it's never empty), so we can't gate the one-time load on `shelves.isEmpty`.
  private var didLoadShelves = false
  private var isFetchingData = false
  private var loadTask: Task<Void, Never>?
  private var featuredTask: Task<Void, Never>?
  
  init(
    itemsService: VideoContentService,
    authState: AuthState,
    errorHandler: ErrorHandler,
    settings: HomeBrowseSettings,
    newEpisodesProvider: NewEpisodesProvider? = nil
  ) {
    self.itemsService = itemsService
    self.newEpisodesProvider = newEpisodesProvider ?? NewEpisodesProvider(contentService: itemsService)
    self.authState = authState
    self.errorHandler = errorHandler
    self.settings = settings
    settings.$ratingSource
      .removeDuplicates()
      .sink { [weak self] _ in self?.publishFreshShelves() }
      .store(in: &bag)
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
    
    // Fetch only the newest movie and series pages. A failed shelf is simply dropped.
    // Only build them once: returning from a pushed detail must not rebuild the list (which
    // would reset the scroll position). Pull-to-refresh goes through `refresh()` instead.
    if !didLoadShelves {
      async let popularResponse = try? itemsService.fetch(
        shortcut: .popular,
        contentType: .movie,
        page: nil,
        forceRefresh: forceRefresh)
      async let newEpisodeEntries = try? newEpisodesProvider.fetch(forceRefresh: forceRefresh)
      var loadedItems: [MediaType: [MediaItem]] = [:]
      for spec in HomeModel.shelfSpecs {
        let items = (try? await itemsService.filter(
          filter: spec.filter,
          page: nil,
          forceRefresh: forceRefresh))?.items ?? []
        if !items.isEmpty { loadedItems[spec.type] = items }
      }

      let popularItems = await popularResponse?.items ?? []
      let personalizedItems = (await newEpisodeEntries ?? [])
        .map(\.item)
        .filter { $0.trailer?.url?.isEmpty == false }
        .prefix(2)

      // Only commit once something came back so a transient failure can retry on next appearance.
      if !loadedItems.isEmpty {
        didLoadShelves = true
        freshItems = loadedItems
        publishFreshShelves()

        // Fall back to fresh shelves only if the dedicated website feed is unavailable.
        let fallbackItems = HomeModel.shelfSpecs.flatMap { loadedItems[$0.type] ?? [] }
        let generalItems = popularItems.isEmpty ? fallbackItems : popularItems
        var heroSeen = Set<Int>()
        let featuredItems = (Array(personalizedItems) + generalItems)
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
    
  }
  
  private func loadFeaturedPreviews(for items: [MediaItem]) async {
    var enriched: [MediaItem] = []
    for item in items {
      guard !Task.isCancelled else { return }
      if item.trailer?.url?.isEmpty == false {
        enriched.append(item)
      } else {
        enriched.append((try? await itemsService.fetchDetails(for: "\(item.id)").item) ?? item)
      }
    }
    guard featured.map(\.id) == items.map(\.id) else { return }
    featured = enriched
  }
  
  @Sendable @MainActor
  func refresh() async {
    guard !isFetchingData else { return }
    didLoadShelves = false
    shelves = Self.skeletonShelves()
    featured = []
    await fetchData(forceRefresh: true)
  }
  
  private func publishFreshShelves() {
    guard !freshItems.isEmpty else { return }
    shelves = Self.shelfSpecs.compactMap { spec in
      guard let items = freshItems[spec.type], !items.isEmpty else { return nil }
      let sorted = items.sorted { lhs, rhs in
        rating(of: lhs) > rating(of: rhs)
      }
      return Shelf(
        title: spec.title.localized,
        items: sorted,
        ranked: false,
        filter: spec.filter)
    }
  }

  private func rating(of item: MediaItem) -> Double {
    switch settings.ratingSource {
    case .imdb: return item.imdbRating ?? 0
    case .kinopoisk: return item.kinopoiskRating ?? 0
    }
  }

  private static func skeletonShelves() -> [Shelf] {
    shelfSpecs.map {
      Shelf(title: $0.title.localized, items: MediaItem.skeletonMock(), ranked: false, filter: $0.filter)
    }
  }
  
  private func subscribeForAuth() {
    authState.$userState.filter({ $0 == .authorized }).first().sink { [weak self] _ in
      Task {
        await self?.fetchData()
      }
    }.store(in: &bag)
  }
  
}
