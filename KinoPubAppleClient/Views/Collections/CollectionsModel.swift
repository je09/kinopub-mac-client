//
//  CollectionsModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation
import KinoPubDomain
import OSLog
import KinoPubLogging
import Combine

/// Sort tabs shown on the Collections screen, mirroring the web /selection sections.
enum CollectionsSort: CaseIterable, Identifiable {
  case new
  case popular
  case views

  var id: Self { self }

  /// Localized pill title.
  var title: String {
    switch self {
    case .new: return "New".localized
    case .popular: return "Popular".localized
    case .views: return "Views".localized
    }
  }

  var domainValue: CollectionSort {
    switch self {
    case .new: return .newest
    case .popular: return .popular
    case .views: return .mostViewed
    }
  }
}

@MainActor
class CollectionsModel: ObservableObject {

  private let authState: AuthState
  private let errorHandler: ErrorHandler
  private let repository: any CollectionsRepository
  private let previewLimit: Int?
  private var bag = Set<AnyCancellable>()

  @Published public var collections: [CuratedCollection] = []
  /// Preview items per collection (keyed by collection id), so each collection renders as a shelf —
  /// the same layout as Bookmarks. Nil until that collection's items have loaded (shows placeholders).
  @Published public var collectionItems: [Int: [MediaSummary]] = [:]
  @Published public var isLoading: Bool = true
  @Published public var selectedSort: CollectionsSort = .new

  private var pagination: Page<CuratedCollection>?
  private var isLoadingMore: Bool = false
  private var loadGeneration = 0
  private var loadTask: Task<Void, Never>?
  private var previewTasks: [Int: Task<Void, Never>] = [:]

  init(
    repository: any CollectionsRepository,
    authState: AuthState,
    errorHandler: ErrorHandler,
    previewLimit: Int? = nil
  ) {
    self.repository = repository
    self.authState = authState
    self.errorHandler = errorHandler
    self.previewLimit = previewLimit
    subscribe()
    loadTask = Task { await fetchCollections() }
  }

  deinit {
    loadTask?.cancel()
    previewTasks.values.forEach { $0.cancel() }
  }

  func fetchCollections() async {
    guard authState.userState == .authorized else {
      subscribeForAuth()
      return
    }

    loadGeneration &+= 1
    let generation = loadGeneration
    previewTasks.values.forEach { $0.cancel() }
    previewTasks.removeAll()
    isLoading = true
    pagination = nil
    collectionItems = [:]
    do {
      let page = try await repository.collections(page: nil, sort: selectedSort.domainValue)
      guard generation == loadGeneration else { return }
      collections = page.items
      pagination = page
      loadItems(
        for: previewLimit.map { Array(page.items.prefix($0)) } ?? page.items,
        generation: generation)
    } catch {
      guard generation == loadGeneration, !error.isCancellationError else { return }
      Logger.app.debug("fetch collections error: \(error)")
      errorHandler.setError(error)
    }
    if generation == loadGeneration { isLoading = false }
  }

  private func loadItems(for collections: [CuratedCollection], generation: Int) {
    for collection in collections {
      previewTasks[collection.id] = Task { [weak self] in
        guard let self else { return }
        let items = (try? await repository.collection(id: collection.id, page: nil).items.items) ?? []
        guard generation == loadGeneration else { return }
        collectionItems[collection.id] = items
      }
    }
  }

  /// Loads the next page when the user scrolls near the end of the grid.
  func loadMoreContent(after collection: CuratedCollection) {
    guard let pagination = pagination, !isLoadingMore else {
      return
    }
    guard pagination.current < pagination.total else {
      return
    }

    let thresholdIndex = collections.index(collections.endIndex, offsetBy: -1)
    guard thresholdIndex == collections.firstIndex(of: collection) else {
      return
    }

    Logger.app.debug("load more collections after: \(collection.id)")
    Task { await fetchNextPage() }
  }

  private func fetchNextPage() async {
    guard let pagination = pagination, !isLoadingMore else { return }
    isLoadingMore = true
    defer { isLoadingMore = false }

    let nextPage = pagination.current + 1
    do {
      let page = try await repository.collections(page: nextPage, sort: selectedSort.domainValue)
      collections.append(contentsOf: page.items)
      self.pagination = page
      loadItems(for: page.items, generation: loadGeneration)
    } catch {
      Logger.app.debug("fetch more collections error: \(error)")
      errorHandler.setError(error)
    }
  }

  @Sendable @MainActor
  func refresh() async {
    errorHandler.reset()
    await fetchCollections()
  }

  private func subscribe() {
    $selectedSort
      .dropFirst()
      .removeDuplicates()
      .sink { [weak self] _ in
        Task { await self?.refresh() }
      }.store(in: &bag)
  }

  private func subscribeForAuth() {
    authState.$userState.filter({ $0 == .authorized }).first().sink { [weak self] _ in
      Task {
        await self?.refresh()
      }
    }.store(in: &bag)
  }

}

nonisolated struct CollectionsRepositoryStub: CollectionsRepository {
  func collections(page: Int?, sort: CollectionSort) async throws -> Page<CuratedCollection> {
    Page(items: [], total: 1, current: page ?? 1, perPage: 0)
  }

  func collection(id: Int, page: Int?) async throws -> CollectionContents {
    CollectionContents(
      collection: nil,
      items: Page(items: [], total: 1, current: page ?? 1, perPage: 0)
    )
  }
}
