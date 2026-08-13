//
//  HistoryModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation
import KinoPubBackend
import KinoPubUI
import OSLog
import KinoPubLogging
import Combine

@MainActor
class HistoryModel: ObservableObject {
  
  private let authState: AuthState
  private let errorHandler: ErrorHandler
  private let contentService: VideoContentService
  private let actionsService: UserActionsService
  private let localProgressStore: LocalWatchProgressStore
  private var bag = Set<AnyCancellable>()
  private var loadGeneration = 0
  private var pagesInFlight = Set<String>()
  private var isSchedulingNextPage = false
  
  @Published public var items: [MediaItem] = MediaItem.skeletonMock()
  @Published public var historyItems: [HistoryItem] = []
  @Published public var pagination: Pagination?
  @Published public var selectedType: MediaType?
  @Published public var toastMessage: ToastMessage?
  
  init(
    itemsService: VideoContentService,
    actionsService: UserActionsService,
    localProgressStore: LocalWatchProgressStore,
    authState: AuthState,
    errorHandler: ErrorHandler
  ) {
    self.contentService = itemsService
    self.actionsService = actionsService
    self.localProgressStore = localProgressStore
    self.authState = authState
    self.errorHandler = errorHandler
    // Load on creation, not via the view's `.task` (unreliable in a compact split view / nested stack).
    Task { await fetchItems() }
  }
  
  // MARK: - Derived state (filtering + day grouping)
  
  /// Whether the screen is still showing the initial skeleton placeholders.
  var isLoadingSkeleton: Bool {
    items.first(where: { $0.skeleton ?? false }) != nil
  }
  
  /// Media types present in the loaded history, in `MediaType.allCases` order. Used to build the filter pills.
  var availableTypes: [MediaType] {
    let present = Set(historyItems.compactMap { MediaType(rawValue: $0.item.type) })
    return MediaType.allCases.filter { present.contains($0) }
  }
  
  /// History items after applying the selected type filter, preserving recency order.
  private var filteredHistoryItems: [HistoryItem] {
    guard let selectedType else { return historyItems }
    return historyItems.filter { $0.item.type == selectedType.rawValue }
  }
  
  /// Filtered history grouped by calendar day, newest day first, recency preserved within a day.
  var groupedSections: [HistorySection] {
    let calendar = Calendar.current
    var order: [Date] = []
    var buckets: [Date: [HistoryItem]] = [:]
    
    for historyItem in filteredHistoryItems {
      let timestamp = historyItem.lastSeen ?? historyItem.time ?? 0
      let day = calendar.startOfDay(for: Date(timeIntervalSince1970: timestamp))
      if buckets[day] == nil {
        buckets[day] = []
        order.append(day)
      }
      buckets[day]?.append(historyItem)
    }
    
    return order
      .sorted(by: >)
      .map { day in
        HistorySection(day: day, items: buckets[day] ?? [])
      }
  }
  
  func fetchItems() async {
    guard authState.userState == .authorized else {
      subscribeForAuth()
      return
    }
    
    let generation = loadGeneration
    let page = pagination.map { $0.current + 1 }
    let pageKey = "\(generation):\(page ?? 1)"
    guard pagesInFlight.insert(pageKey).inserted else { return }
    defer { pagesInFlight.remove(pageKey) }
    
    do {
      let data = try await contentService.fetchHistory(page: page)
      guard generation == loadGeneration else { return }
      handleData(data)
    } catch {
      guard generation == loadGeneration, !error.isCancellationError else { return }
      Logger.app.debug("fetch history error: \(error)")
      errorHandler.setError(error)
    }
  }
  
  private func handleData(_ data: HistoryData) {
    let newItems = data.history.map { $0.item }
    if isLoadingSkeleton {
      items = newItems
      historyItems = data.history
    } else {
      items.append(contentsOf: newItems)
      historyItems.append(contentsOf: data.history)
    }
    pagination = data.pagination
  }

  /// The model is cached across sidebar switches, so every visible entry must replace stale data
  /// with a fresh first page from the authoritative History API.
  func refreshOnAppear() {
    Task { await refreshLatest() }
  }

  private func refreshLatest() async {
    loadGeneration &+= 1
    let generation = loadGeneration
    pagesInFlight.removeAll()
    isSchedulingNextPage = false
    do {
      let data = try await contentService.fetchHistory(page: 1)
      guard generation == loadGeneration else { return }
      historyItems = data.history
      items = data.history.map(\.item)
      pagination = data.pagination
      errorHandler.reset()
    } catch {
      guard generation == loadGeneration, !error.isCancellationError else { return }
      Logger.app.debug("refresh history error: \(error)")
      errorHandler.setError(error)
    }
  }
  
  func loadMoreContent(after item: MediaItem) {
    guard let pagination = pagination else {
      return
    }
    
    if items.last == item, pagination.current < pagination.total, !isSchedulingNextPage {
      isSchedulingNextPage = true
      Logger.app.debug("load more history after item: \(item.id)")
      Task {
        await fetchItems()
        isSchedulingNextPage = false
      }
    }
  }
  
  /// Removes the exact history entry when the API provides its media id; older payloads fall back
  /// to clearing the whole title. This keeps other watched episodes from disappearing unexpectedly.
  func removeFromHistory(_ historyItem: HistoryItem) {
    let previousHistory = historyItems
    let previousItems = items
    let itemId = historyItem.item.id
    if historyItem.media?.id != nil {
      historyItems.removeAll { $0.uniqueID == historyItem.uniqueID }
      if !historyItems.contains(where: { $0.item.id == itemId }) {
        items.removeAll { $0.id == itemId }
      }
    } else {
      historyItems.removeAll { $0.item.id == itemId }
      items.removeAll { $0.id == itemId }
      localProgressStore.clear(id: itemId)
    }
    Task {
      do {
        if let mediaId = historyItem.media?.id {
          try await actionsService.clearHistory(forMedia: mediaId)
        } else {
          try await actionsService.clearHistory(forItem: itemId)
        }
        toastMessage = .info("Removed from history".localized)
      } catch {
        historyItems = previousHistory
        items = previousItems
        Logger.app.debug("clear history error: \(error)")
        errorHandler.setError(error)
      }
    }
  }
  
  @Sendable @MainActor
  func refresh() async {
    loadGeneration &+= 1
    pagesInFlight.removeAll()
    isSchedulingNextPage = false
    items = MediaItem.skeletonMock()
    historyItems = []
    pagination = nil
    errorHandler.reset()
    Logger.app.debug("refetch history")
    await fetchItems()
  }
  
  private func subscribeForAuth() {
    authState.$userState.filter({ $0 == .authorized }).first().sink { [weak self] _ in
      Task {
        await self?.refresh()
      }
    }.store(in: &bag)
  }
  
}

/// A single day's worth of history entries, used to render a grouped section.
struct HistorySection: Identifiable {
  let day: Date
  let items: [HistoryItem]
  
  var id: Date { day }
  
  /// Localized header: "Today"/"Yesterday" when applicable, otherwise a medium localized date.
  var title: String {
    let calendar = Calendar.current
    if calendar.isDateInToday(day) {
      return "Today".localized
    }
    if calendar.isDateInYesterday(day) {
      return "Yesterday".localized
    }
    return day.formatted(date: .abbreviated, time: .omitted)
  }
}
