import Foundation
import KinoPubBackend
import KinoPubData
import KinoPubDomain

/// Shared projection of subscribed series that have genuinely recent unwatched episodes.
/// Home and New Episodes use the same detailed items so trailer/date enrichment is performed once.
@MainActor
final class NewEpisodesProvider {
  nonisolated struct Entry: @unchecked Sendable {
    let serial: WatchingSerial
    let item: MediaItem
    /// Domain watching entry (the view consumes this; the serial DTO stays in the service).
    let watchingEntry: WatchingEntry?
  }

  private nonisolated struct Candidate: @unchecked Sendable {
    let serial: WatchingSerial
  }

  private static let recentWindow: TimeInterval = 14 * 24 * 60 * 60
  private static let supportedTypes: Set<String> = ["serial", "docuserial", "tvshow"]

  private let contentService: VideoContentService
  private var cachedEntries: [Entry]?
  private var loadTask: Task<[Entry], Error>?

  init(contentService: VideoContentService) {
    self.contentService = contentService
  }

  func fetch(forceRefresh: Bool = false) async throws -> [Entry] {
    if forceRefresh {
      loadTask?.cancel()
      loadTask = nil
      cachedEntries = nil
    } else if let cachedEntries {
      return cachedEntries
    } else if let loadTask {
      return try await loadTask.value
    }

    let service = contentService
    let task = Task { @MainActor in
      let data = try await service.fetchWatchingSerials(subscribed: 1, type: nil)
      let candidates = data.items.filter {
        Self.supportedTypes.contains($0.type) && ($0.new ?? 0) > 0
      }
      let cutoff = Date().timeIntervalSince1970 - Self.recentWindow

      return await withTaskGroup(of: Entry?.self, returning: [Entry].self) { group in
        for serial in candidates {
          let candidate = Candidate(serial: serial)
          group.addTask {
            guard let item = try? await service.fetchDetails(for: "\(candidate.serial.id)").item,
                  Double(item.updatedAt ?? 0) >= cutoff
            else { return nil }
            return Entry(
              serial: candidate.serial,
              item: item,
              watchingEntry: WatchingEntryMapper.map(candidate.serial))
          }
        }

        var entries: [Entry] = []
        for await entry in group {
          if let entry { entries.append(entry) }
        }
        return entries.sorted { lhs, rhs in
          (lhs.item.updatedAt ?? 0) > (rhs.item.updatedAt ?? 0)
        }
      }
    }
    loadTask = task

    do {
      let entries = try await task.value
      guard !Task.isCancelled else { throw CancellationError() }
      cachedEntries = entries
      loadTask = nil
      return entries
    } catch {
      loadTask = nil
      throw error
    }
  }
}
