//
//  HistoryModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation
import KinoPubDomain
import KinoPubUI
import OSLog
import KinoPubLogging
import Combine

@MainActor
class HistoryModel: ObservableObject {
  
  private let authState: AuthState
  private let errorHandler: ErrorHandler
  private let repository: any HistoryRepository
  private let localProgressStore: LocalWatchProgressStore
  private var bag = Set<AnyCancellable>()
  private var loadGeneration = 0
  private var pagesInFlight = Set<String>()
  private var isSchedulingNextPage = false
  
  @Published public var entries: [HistoryEntry] = HistoryEntry.skeletons()
  @Published public var pagination: HistoryPage?
  @Published public var selectedKind: MediaKind?
  @Published public var toastMessage: ToastMessage?
  
  init(
    repository: any HistoryRepository,
    localProgressStore: LocalWatchProgressStore,
    authState: AuthState,
    errorHandler: ErrorHandler
  ) {
    self.repository = repository
    self.localProgressStore = localProgressStore
    self.authState = authState
    self.errorHandler = errorHandler
    // Load on creation, not via the view's `.task` (unreliable in a compact split view / nested stack).
    Task { await fetchEntries() }
  }
  
  // MARK: - Derived state (filtering + day grouping)
  
  /// Whether the screen is still showing the initial skeleton placeholders.
  var isLoadingSkeleton: Bool {
    entries.contains(where: \.isContentPlaceholder)
  }
  
  /// Media kinds present in the loaded history, in display order. Used to build the filter pills.
  var availableKinds: [MediaKind] {
    var seen = Set<String>()
    var kinds: [MediaKind] = []
    for entry in entries where !entry.isContentPlaceholder {
      if seen.insert(entry.kind.rawValue).inserted {
        kinds.append(entry.kind)
      }
    }
    return kinds
  }
  
  /// History entries after applying the selected kind filter, preserving recency order.
  private var filteredEntries: [HistoryEntry] {
    guard let selectedKind else { return entries }
    return entries.filter { $0.kind == selectedKind }
  }
  
  /// Filtered history grouped by calendar day, newest day first, recency preserved within a day.
  var groupedSections: [HistorySection] {
    let calendar = Calendar.current
    var order: [Date] = []
    var buckets: [Date: [HistoryEntry]] = [:]
    
    for entry in filteredEntries where !entry.isContentPlaceholder {
      let timestamp = entry.lastSeen?.timeIntervalSince1970 ?? 0
      let day = calendar.startOfDay(for: Date(timeIntervalSince1970: timestamp))
      if buckets[day] == nil {
        buckets[day] = []
        order.append(day)
      }
      buckets[day]?.append(entry)
    }
    
    return order
      .sorted(by: >)
      .map { day in
        HistorySection(day: day, items: buckets[day] ?? [])
      }
  }
  
  func fetchEntries() async {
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
      let page = try await repository.history(page: page)
      guard generation == loadGeneration else { return }
      handle(page)
    } catch {
      guard generation == loadGeneration, !error.isCancellationError else { return }
      Logger.app.debug("fetch history error: \(error)")
      errorHandler.setError(error)
    }
  }
  
  private func handle(_ page: HistoryPage) {
    if isLoadingSkeleton {
      entries = page.entries
    } else {
      entries.append(contentsOf: page.entries)
    }
    pagination = page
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
      let page = try await repository.history(page: 1)
      guard generation == loadGeneration else { return }
      entries = page.entries
      pagination = page
      errorHandler.reset()
    } catch {
      guard generation == loadGeneration, !error.isCancellationError else { return }
      Logger.app.debug("refresh history error: \(error)")
      errorHandler.setError(error)
    }
  }
  
  func loadMoreContent(after entry: HistoryEntry) {
    guard let pagination = pagination else { return }
    
    if entries.last == entry, pagination.hasMore, !isSchedulingNextPage {
      isSchedulingNextPage = true
      Logger.app.debug("load more history after: \(entry.contentID.description)")
      Task {
        await fetchEntries()
        isSchedulingNextPage = false
      }
    }
  }
  
  /// Removes the exact history entry when the API provides its media reference; otherwise falls
  /// back to clearing the whole title. This keeps other watched episodes from disappearing.
  func removeFromHistory(_ historyItem: HistoryEntry) {
    let previous = entries
    if historyItem.mediaID != nil {
      entries.removeAll { $0.uniqueID == historyItem.uniqueID }
    } else {
      entries.removeAll { $0.contentID == historyItem.contentID }
      localProgressStore.clear(historyItem.contentID)
    }
    Task {
      do {
        try await repository.clear(historyItem)
        toastMessage = .info("Removed from history".localized)
      } catch {
        entries = previous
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
    entries = HistoryEntry.skeletons()
    pagination = nil
    errorHandler.reset()
    Logger.app.debug("refetch history")
    await fetchEntries()
  }
  
  private func subscribeForAuth() {
    authState.$userState.filter({ $0 == .authorized }).first().sink { [weak self] _ in
      Task {
        await self?.refresh()
      }
    }.store(in: &bag)
  }
  
}

// MARK: - Placeholder skeletons

extension HistoryEntry {
  /// Transient loading placeholders shown while history is in flight.
  static func skeletons() -> [HistoryEntry] {
    (0..<12).compactMap { index in
      guard let contentID = ProviderID(rawValue: "ui.history.placeholder").flatMap({
        ContentID(provider: $0, rawValue: "skeleton-\(index)")
      }) else { return nil }
      return HistoryEntry(
        contentID: contentID,
        kind: MediaKind(rawType: "movie"),
        localizedTitle: "",
        originalTitle: "",
        isPlaceholder: true)
    }
  }
}

/// A single day's worth of history entries, used to render a grouped section.
struct HistorySection: Identifiable {
  let day: Date
  let items: [HistoryEntry]
  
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
