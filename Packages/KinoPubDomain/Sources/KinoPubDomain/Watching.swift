import Foundation

/// Provider-neutral subscribed-series / watchlist entry.
public struct WatchingEntry: Equatable, Hashable, Sendable, Identifiable {
  public let contentID: ContentID
  public let kind: MediaKind
  public let localizedTitle: String
  public let originalTitle: String
  public let posterURL: URL?
  public let totalEpisodes: Int?
  public let watchedEpisodes: Int?
  public let newCount: Int?

  public var id: ContentID { contentID }

  public init(
    contentID: ContentID,
    kind: MediaKind,
    localizedTitle: String,
    originalTitle: String,
    posterURL: URL? = nil,
    totalEpisodes: Int? = nil,
    watchedEpisodes: Int? = nil,
    newCount: Int? = nil
  ) {
    self.contentID = contentID
    self.kind = kind
    self.localizedTitle = localizedTitle
    self.originalTitle = originalTitle
    self.posterURL = posterURL
    self.totalEpisodes = totalEpisodes
    self.watchedEpisodes = watchedEpisodes
    self.newCount = newCount
  }
}

public protocol WatchingRepository: Sendable {
  /// The user's subscribed series feed (watchlist).
  func serials() async throws -> [WatchingEntry]
  /// The user's watched-movies feed.
  func movies() async throws -> [WatchingEntry]
}
