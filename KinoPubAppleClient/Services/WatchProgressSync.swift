import Foundation
import KinoPubDomain
import KinoPubLogging
import OSLog

nonisolated struct WatchProgressMark: Equatable, Sendable {
  let id: Int
  let provider: ProviderID
  let video: Int?
  let season: Int?
  let time: Int

  var identity: String {
    "\(provider.rawValue)|\(id)|\(season.map(String.init) ?? "-")|\(video.map(String.init) ?? "-")"
  }
}

actor WatchProgressSync {
  private let actionsService: any UserActionsService
  /// The provider this sync can push to (the kino.pub actions service); decided at composition.
  private let supportedProvider: ProviderID
  private var pending: [WatchProgressMark] = []
  private var latestTimes: [String: Int] = [:]
  private var worker: Task<Void, Never>?

  init(actionsService: any UserActionsService, supportedProvider: ProviderID) {
    self.actionsService = actionsService
    self.supportedProvider = supportedProvider
  }

  /// Local-first: the player records locally for every provider and enqueues here; this sync
  /// (the kino.pub adapter) only pushes what it can serve. Anime365 has no watch-mark endpoint.
  func enqueue(_ mark: WatchProgressMark) {
    guard canSyncResume(forProvider: mark.provider) else { return }
    guard mark.time > (latestTimes[mark.identity] ?? -1) else { return }
    latestTimes[mark.identity] = mark.time

    if let index = pending.lastIndex(where: { $0.identity == mark.identity }) {
      pending[index] = WatchProgressMark(
        id: mark.id,
        provider: mark.provider,
        video: mark.video,
        season: mark.season,
        time: max(pending[index].time, mark.time))
    } else {
      pending.append(mark)
    }

    guard worker == nil else { return }
    worker = Task { await drain() }
  }

  /// Whether this sync serves the item's provider. It wraps the kino.pub actions service, so
  /// Anime365 resumes are remembered locally only (its API has no watch-mark endpoint).
  nonisolated func canSyncResume(for contentID: ContentID) -> Bool {
    canSyncResume(forProvider: contentID.provider)
  }

  nonisolated func canSyncResume(forProvider provider: ProviderID) -> Bool {
    provider == supportedProvider
  }

  /// Server-recorded resume position (seconds) for a video/episode, or 0. The transport payload is
  /// unwrapped here so the player never sees the mark DTO.
  func fetchResumeTime(id: Int, video: Int?, season: Int?) async throws -> Int {
    let data = try await actionsService.fetchWatchMark(id: id, video: video, season: season)
    let seconds = data.item.videos?.first?.time
      ?? data.item.seasons?.first?.episodes.first?.time
      ?? 0
    return Int(seconds)
  }

  func shutdown() {
    worker?.cancel()
    worker = nil
    pending.removeAll()
  }

  func waitUntilIdle() async {
    while worker != nil {
      await Task.yield()
    }
  }

  private func drain() async {
    while !Task.isCancelled, !pending.isEmpty {
      let next = pending.removeFirst()
      do {
        try await actionsService.markWatch(
          id: next.id,
          time: next.time,
          video: next.video,
          season: next.season)
      } catch is CancellationError {
        break
      } catch {
        Logger.app.error("Failed to save watch mark: \(error)")
      }
    }
    worker = nil
  }
}
