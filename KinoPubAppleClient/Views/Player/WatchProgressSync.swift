import Foundation
import KinoPubLogging
import OSLog

nonisolated struct WatchProgressMark: Equatable, Sendable {
  let id: Int
  let video: Int?
  let season: Int?
  let time: Int

  var identity: String {
    "\(id)|\(season.map(String.init) ?? "-")|\(video.map(String.init) ?? "-")"
  }
}

actor WatchProgressSync {
  private let actionsService: any UserActionsService
  private var pending: [WatchProgressMark] = []
  private var latestTimes: [String: Int] = [:]
  private var worker: Task<Void, Never>?

  init(actionsService: any UserActionsService) {
    self.actionsService = actionsService
  }

  func enqueue(_ mark: WatchProgressMark) {
    guard mark.time > (latestTimes[mark.identity] ?? -1) else { return }
    latestTimes[mark.identity] = mark.time

    if let index = pending.lastIndex(where: { $0.identity == mark.identity }) {
      pending[index] = WatchProgressMark(
        id: mark.id,
        video: mark.video,
        season: mark.season,
        time: max(pending[index].time, mark.time))
    } else {
      pending.append(mark)
    }

    guard worker == nil else { return }
    worker = Task { await drain() }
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
