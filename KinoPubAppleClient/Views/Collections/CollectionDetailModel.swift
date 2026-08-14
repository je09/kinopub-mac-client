//
//  CollectionDetailModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation
import KinoPubDomain
import OSLog
import KinoPubLogging

/// Client-side sort for an already-loaded list of media items (used where the API can't sort for us:
/// a single collection's items, an actor's/director's filmography opened from a detail page, etc.).
enum MediaItemsSort: CaseIterable, Identifiable {
  case `default`
  case title
  case year
  case rating

  var id: Self { self }

  var localizedTitle: String {
    switch self {
    case .default: return "Default".localized
    case .title: return "Title".localized
    case .year: return "Year".localized
    case .rating: return "Rating".localized
    }
  }

  /// Returns `items` sorted by this option (`.default` keeps the provider order).
  func sorted(_ items: [MediaSummary]) -> [MediaSummary] {
    switch self {
    case .default:
      return items
    case .title:
      return items.sorted { $0.localizedTitle.localizedCaseInsensitiveCompare($1.localizedTitle) == .orderedAscending }
    case .year:
      return items.sorted { $0.year > $1.year }
    case .rating:
      return items.sorted { ($0.kinopoiskRating ?? $0.imdbRating ?? 0) > ($1.kinopoiskRating ?? $1.imdbRating ?? 0) }
    }
  }
}

@MainActor
class CollectionDetailModel: ObservableObject {

  private let errorHandler: ErrorHandler
  private let repository: any CollectionsRepository

  /// The collection metadata. Replaced with the richer payload once the detail loads.
  @Published public var collection: CuratedCollection

  @Published public var items: [MediaSummary] = []
  @Published public var isLoading: Bool = true
  @Published public var selectedSort: MediaItemsSort = .default {
    didSet { applySort() }
  }

  /// The unsorted items as returned by the API; `items` is the sorted view of this.
  private var rawItems: [MediaSummary] = []
  private var pagination: Page<MediaSummary>?
  private var isLoadingPage = false

  init(
    collection: CuratedCollection,
    repository: any CollectionsRepository,
    errorHandler: ErrorHandler
  ) {
    self.collection = collection
    self.repository = repository
    self.errorHandler = errorHandler
  }

  /// The films count to show in the header: prefer the API meta, fall back to loaded items.
  var itemsCountText: Int {
    collection.itemsCount ?? rawItems.count
  }

  func fetchItems(reset: Bool = true) async {
    guard !isLoadingPage else { return }
    isLoadingPage = true
    if reset {
      isLoading = true
      rawItems = []
      pagination = nil
    }
    defer {
      isLoadingPage = false
      isLoading = false
    }
    do {
      let response = try await repository.collection(
        id: collection.id,
        page: reset ? nil : pagination?.nextPage)
      collection = response.collection ?? collection
      let known = Set(rawItems.map(\.id))
      rawItems.append(contentsOf: response.items.items.filter { !known.contains($0.id) })
      pagination = response.items
      applySort()
    } catch {
      Logger.app.debug("fetch collection items error: \(error)")
      errorHandler.setError(error)
    }
  }

  func loadMore(after item: MediaSummary) {
    guard items.last?.id == item.id,
      let pagination,
      pagination.current < pagination.total
    else { return }
    Task { await fetchItems(reset: false) }
  }

  private func applySort() {
    items = selectedSort.sorted(rawItems)
  }

  @Sendable @MainActor
  func refresh() async {
    errorHandler.reset()
    await fetchItems()
  }

}
