//
//  WatchingModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation
import KinoPubBackend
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
  var mediaType: MediaType { MediaType(rawValue: rawValue) ?? .serial }
  var title: String { mediaType.title }

  static func available(for tab: WatchingTab) -> [Self] {
    tab == .newEpisodes ? [.serial, .docuserial, .tvshow] : allCases
  }
}

@MainActor
class WatchingModel: ObservableObject {
  
  private let authState: AuthState
  private let errorHandler: ErrorHandler
  private let contentService: VideoContentService
  private let libraryState: LibraryViewState
  private var bag = Set<AnyCancellable>()
  private var loadGeneration = 0
  private static let recentEpisodeWindow: TimeInterval = 14 * 24 * 60 * 60
  
  @Published public var serials: [WatchingSerial] = []
  @Published public var isLoading: Bool = true
  /// Fixed for the lifetime of the screen — "New episodes" and "Watching" are now two separate
  /// top-level destinations rather than tabs inside one screen.
  public let tab: WatchingTab
  @Published public var contentType: WatchingContentType = .serial
  
  init(
    itemsService: VideoContentService,
    libraryState: LibraryViewState,
    authState: AuthState,
    errorHandler: ErrorHandler,
    tab: WatchingTab = .newEpisodes
  ) {
    self.contentService = itemsService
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
        // New Episodes is a projection of the user's subscribed feed, not the endpoint's default
        // suggestions. The API ignores `type`, so narrow by type and positive unwatched count here.
        let data = try await contentService.fetchWatchingSerials(subscribed: 1, type: nil)
        let candidates = data.items.filter {
          $0.type == contentType.rawValue && ($0.new ?? 0) > 0
        }
        let recentIDs = await recentlyUpdatedIDs(in: candidates)
        guard generation == loadGeneration else { return }
        serials = candidates.filter { recentIDs.contains($0.id) }
      case .watchlist:
        if contentType == .movie {
          let data = try await contentService.fetchWatchingMovies()
          guard generation == loadGeneration else { return }
          serials = data.items
        } else {
          let data = try await contentService.fetchWatchingSerials(subscribed: 1, type: nil)
          guard generation == loadGeneration else { return }
          serials = data.items.filter { $0.type == contentType.rawValue }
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
  
  /// `/watching/serials` exposes unread counts but no release date. Item details provide the only
  /// content-update timestamp, so New Episodes is subscribed + unread + updated in the last 14 days.
  private func recentlyUpdatedIDs(in candidates: [WatchingSerial]) async -> Set<Int> {
    let service = contentService
    let cutoff = Date().timeIntervalSince1970 - Self.recentEpisodeWindow
    let candidateIDs = candidates.map(\.id)
    return await withTaskGroup(of: Int?.self, returning: Set<Int>.self) { group in
      for id in candidateIDs {
        group.addTask {
          guard let item = try? await service.fetchDetails(for: "\(id)").item,
                Double(item.updatedAt ?? 0) >= cutoff
          else { return nil }
          return id
        }
      }
      var ids = Set<Int>()
      for await id in group {
        if let id { ids.insert(id) }
      }
      return ids
    }
  }

  func removeFromWatching(_ serial: WatchingSerial) async {
    let previous = serials
    serials.removeAll { $0.id == serial.id }
    do {
      try await libraryState.setWatchlist(itemId: serial.id, value: false)
    } catch {
      serials = previous
      errorHandler.setError(error)
    }
  }

  func setWatched(_ serial: WatchingSerial, value: Bool) async {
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
    guard tab == .newEpisodes else { return }
    Task { await refresh() }
  }

  @Sendable @MainActor
  func refresh() async {
    errorHandler.reset()
    Logger.app.debug("refetch watching serials")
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
