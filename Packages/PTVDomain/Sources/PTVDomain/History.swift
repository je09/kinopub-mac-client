import Foundation

/// Provider-neutral history entry. `mediaID` is an opaque transport media reference used by the
/// clearing endpoint to remove a single watched episode/video instead of the whole title.
public struct HistoryEntry: Equatable, Hashable, Sendable, Identifiable {
  public let contentID: ContentID
  public let kind: MediaKind
  public let localizedTitle: String
  public let originalTitle: String
  public let posterURL: URL?
  public let lastSeen: Date?
  public let episodeSubtitle: String?
  public let mediaID: Int?
  /// UI placeholder marker (loading skeletons), mirroring `MediaSummary.isSkeleton`.
  public let isPlaceholder: Bool

  public var id: ContentID { contentID }

  /// Collision-free identity for `ForEach`: a series can appear in several entries with the same
  /// content id (different episodes), so grid keying by `id` alone recycles cells.
  public var uniqueID: String {
    "\(contentID.rawValue)-\(mediaID.map(String.init) ?? "-")-\(Int(lastSeen?.timeIntervalSince1970 ?? 0))"
  }

  public init(
    contentID: ContentID,
    kind: MediaKind,
    localizedTitle: String,
    originalTitle: String,
    posterURL: URL? = nil,
    lastSeen: Date? = nil,
    episodeSubtitle: String? = nil,
    mediaID: Int? = nil,
    isPlaceholder: Bool = false
  ) {
    self.contentID = contentID
    self.kind = kind
    self.localizedTitle = localizedTitle
    self.originalTitle = originalTitle
    self.posterURL = posterURL
    self.lastSeen = lastSeen
    self.episodeSubtitle = episodeSubtitle
    self.mediaID = mediaID
    self.isPlaceholder = isPlaceholder
  }
}

public struct HistoryPage: Equatable, Sendable {
  public let entries: [HistoryEntry]
  public let total: Int
  public let current: Int
  public let perPage: Int

  public init(entries: [HistoryEntry], total: Int, current: Int, perPage: Int) {
    self.entries = entries
    self.total = total
    self.current = current
    self.perPage = perPage
  }

  public var hasMore: Bool { current < total }
  public var nextPage: Int { current + 1 }
}

public protocol HistoryRepository: Sendable {
  func history(page: Int?) async throws -> HistoryPage
  /// Clears a single watched entry when `entry.mediaID` is present, else the whole title.
  func clear(_ entry: HistoryEntry) async throws
}
