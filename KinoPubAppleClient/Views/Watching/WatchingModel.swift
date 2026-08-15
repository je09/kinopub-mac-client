//
//  WatchingModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation
import KinoPubData
import KinoPubDomain
import OSLog
import KinoPubLogging
import Combine

// Top-level tabs of the "Watching" screen, mirroring kino.pub:
// - newEpisodes: subscribed series with unread episodes and a recent content update
// - watchlist: the full list of subscribed serials ("My series")
enum WatchingTab: String, CaseIterable, Identifiable, Hashable {
  case newEpisodes = "new"
  case watchlist
  
  var id: String { rawValue }
  
  var title: String {
    switch self {
    case .newEpisodes:
      return "New episodes"
    case .watchlist:
      return "My series"
    }
  }
}

/// Shared content switcher for both Watching destinations. New Episodes excludes movies because
/// movie progress has no episode concept; every overlapping type keeps the same title and order.
enum WatchingContentType: String, CaseIterable, Identifiable {
  case serial
  case docuserial
  case tvshow
  case movie

  var id: String { rawValue }
  var title: String {
    switch self {
    case .serial: return "Serial"
    case .docuserial: return "Documental Series"
    case .tvshow: return "TV Show"
    case .movie: return "Movie"
    }
  }

  static func available(for tab: WatchingTab) -> [Self] {
    tab == .newEpisodes ? [.serial, .docuserial, .tvshow] : allCases
  }
}

@MainActor
class WatchingModel: ObservableObject {
  
  private let authState: AuthState
  private let errorHandler: ErrorHandler
  private let watchingRepository: any WatchingRepository
  private let newEpisodesProvider: NewEpisodesProvider
  /// Anime365 airing-series feed merged into the New Episodes tab (composition-provided).
  private let secondaryNewEpisodes: (@Sendable () async throws -> [WatchingEntry])?
  private let libraryState: LibraryViewState
  private var bag = Set<AnyCancellable>()
  private var loadGeneration = 0
  
  @Published public var serials: [WatchingEntry] = []
  @Published public var isLoading: Bool = true
  /// Fixed for the lifetime of the screen — "New episodes" and "Watching" are now two separate
  /// top-level destinations rather than tabs inside one screen.
  public let tab: WatchingTab
  @Published public var contentType: WatchingContentType = .serial
  
  init(
    watchingRepository: any WatchingRepository,
    libraryState: LibraryViewState,
    authState: AuthState,
    errorHandler: ErrorHandler,
    tab: WatchingTab = .newEpisodes,
    newEpisodesProvider: NewEpisodesProvider,
    secondaryNewEpisodes: (@Sendable () async throws -> [WatchingEntry])? = nil
  ) {
    self.watchingRepository = watchingRepository
    self.newEpisodesProvider = newEpisodesProvider
    self.secondaryNewEpisodes = secondaryNewEpisodes
    self.libraryState = libraryState
    self.authState = authState
    self.errorHandler = errorHandler
    self.tab = tab
    subscribeForReload()
    libraryState.watchlistDidChange
      .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
      .sink { [weak self] in Task { await self?.refresh() } }
      .store(in: &bag)
    // Load as soon as the model exists, decoupled from the view's `.task` (which doesn't reliably
    // fire across the compact ↔ regular split-view transition / the sidebar detail's nested stack).
    // `fetchItems` no-ops until authorized and retries via `subscribeForAuth`.
    Task { await fetchItems() }
  }
  
  /// Merged feeds can repeat a content id (kino + Anime365, or an airing series in both lists);
  /// SwiftUI grids crash on duplicate ids.
  private static func deduplicated(_ entries: [WatchingEntry]) -> [WatchingEntry] {
    var seen = Set<ContentID>()
    return entries.filter { seen.insert($0.contentID).inserted }
  }

  func fetchItems() async {
    guard authState.userState == .authorized else {
      subscribeForAuth()
      return
    }
    
    loadGeneration &+= 1
    let generation = loadGeneration
    isLoading = true
    do {
      switch tab {
      case .newEpisodes:
        let entries = try await newEpisodesProvider.fetch()
        let kino = entries.compactMap { WatchingEntryMapper.map($0.serial) }
        let anime = (try? await secondaryNewEpisodes?()) ?? []
        guard generation == loadGeneration else { return }
        serials = Self.deduplicated(kino + anime)
          .filter { $0.kind.rawValue == contentType.rawValue }
      case .watchlist:
        if contentType == .movie {
          let movies = try await watchingRepository.movies()
          guard generation == loadGeneration else { return }
          serials = Self.deduplicated(movies)
        } else {
          let all = try await watchingRepository.serials()
          guard generation == loadGeneration else { return }
          serials = Self.deduplicated(all).filter { $0.kind.rawValue == contentType.rawValue }
        }
      }
      if generation == loadGeneration { isLoading = false }
    } catch {
      guard generation == loadGeneration, !error.isCancellationError else { return }
      Logger.app.debug("fetch watching serials error: \(error)")
      isLoading = false
      errorHandler.setError(error)
    }
  }
  
  func removeFromWatching(_ serial: WatchingEntry) async {
    let previous = serials
    serials.removeAll { $0.id == serial.id }
    do {
      try await libraryState.setWatchlist(itemId: serial.id, value: false)
    } catch {
      serials = previous
      errorHandler.setError(error)
    }
  }

  func setWatched(_ serial: WatchingEntry, value: Bool) async {
    do {
      try await libraryState.setMovieWatched(itemId: serial.id, value: value)
    } catch {
      errorHandler.setError(error)
    }
  }

  func select(contentType: WatchingContentType) {
    guard WatchingContentType.available(for: tab).contains(contentType),
          contentType != self.contentType else { return }
    self.contentType = contentType
  }
  
  /// New Episodes is cached across sidebar switches, so always refetch its authoritative API
  /// projection when the destination becomes visible again.
  func refreshOnAppear() {
    guard tab == .newEpisodes, !isLoading else { return }
    Task { await refresh() }
  }

  @Sendable @MainActor
  func refresh() async {
    errorHandler.reset()
    Logger.app.debug("refetch watching serials")
    if tab == .newEpisodes {
      _ = try? await newEpisodesProvider.fetch(forceRefresh: true)
    }
    await fetchItems()
  }
  
  private func subscribeForReload() {
    $contentType
      .dropFirst()
      .removeDuplicates()
      .sink { [weak self] _ in
        self?.serials = []
        Task { await self?.fetchItems() }
      }
      .store(in: &bag)
  }
  
  private func subscribeForAuth() {
    authState.$userState.filter({ $0 == .authorized }).first().sink { [weak self] _ in
      Task {
        await self?.refresh()
      }
    }.store(in: &bag)
  }
  
}
