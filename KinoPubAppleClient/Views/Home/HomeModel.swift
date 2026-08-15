//
//  HomeModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation
import KinoPubDomain
import OSLog
import KinoPubLogging
import Combine

@MainActor
class HomeModel: ObservableObject {

  private let authState: AuthState
  private let errorHandler: ErrorHandler
  private let homeFeedRepository: any HomeFeedRepository
  private let settings: HomeBrowseSettings
  private var bag = Set<AnyCancellable>()
  private var freshShelves: [HomeShelf] = []

  @Published public var shelves: [HomeShelf] = HomeModel.skeletonShelves()
  @Published public var featured: [HomeHeroItem] = []
  private var didLoadShelves = false
  private var isFetchingData = false
  private var loadTask: Task<Void, Never>?

  init(
    homeFeedRepository: any HomeFeedRepository,
    authState: AuthState,
    errorHandler: ErrorHandler,
    settings: HomeBrowseSettings
  ) {
    self.homeFeedRepository = homeFeedRepository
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
  }

  func fetchData(forceRefresh: Bool = false) async {
    guard !isFetchingData else { return }
    guard authState.userState == .authorized else {
      subscribeForAuth()
      return
    }

    isFetchingData = true
    defer { isFetchingData = false }

    // Fetch the Home feed once: returning from a pushed detail must not rebuild the list (which
    // would reset the scroll position). Pull-to-refresh goes through `refresh()` instead.
    if !didLoadShelves {
      do {
        let feed = try await homeFeedRepository.home(forceRefresh: forceRefresh)
        didLoadShelves = true
        freshShelves = feed.shelves
        publishFreshShelves()
        featured = feed.hero
      } catch {
        guard !error.isCancellationError else { return }
        Logger.app.debug("fetch home feed error: \(error)")
        errorHandler.setError(error)
      }
    }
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
    guard !freshShelves.isEmpty else { return }
    shelves = freshShelves.compactMap { shelf in
      let sorted = shelf.items.sorted { lhs, rhs in
        rating(of: lhs) > rating(of: rhs)
      }
      return HomeShelf(title: shelf.title, items: sorted, ranked: shelf.ranked)
    }
  }

  private func rating(of item: MediaSummary) -> Double {
    switch settings.ratingSource {
    case .imdb: return item.imdbRating ?? 0
    case .kinopoisk: return item.kinopoiskRating ?? 0
    }
  }

  private static func skeletonShelves() -> [HomeShelf] {
    [
      HomeShelf(title: "New Movies".localized, items: MediaSummary.skeletonMock(), ranked: false),
      HomeShelf(title: "New Series".localized, items: MediaSummary.skeletonMock(), ranked: false),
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
