import Foundation

/// Provider-neutral pagination envelope. `offset` is the starting index of `items`; `hasMore`
/// tells the caller whether a subsequent page exists.
public struct CatalogPage<Item: Equatable & Sendable>: Equatable, Sendable {
  public let items: [Item]
  public let offset: Int
  public let total: Int?
  public let hasMore: Bool

  public init(items: [Item], offset: Int, total: Int?, hasMore: Bool) {
    self.items = items
    self.offset = offset
    self.total = total
    self.hasMore = hasMore
  }
}

/// Provider-neutral catalog filter. Only fields the provider advertises are used; unknown filter
/// values are preserved and validated by the mapping layer.
public struct MediaQuery: Equatable, Sendable {
  public let query: String?
  public let kind: MediaKind?
  public let genre: String?
  public let sort: String?
  public let limit: Int?
  public let offset: Int

  public init(
    query: String? = nil,
    kind: MediaKind? = nil,
    genre: String? = nil,
    sort: String? = nil,
    limit: Int? = nil,
    offset: Int = 0
  ) {
    self.query = query
    self.kind = kind
    self.genre = genre
    self.sort = sort
    self.limit = limit
    self.offset = offset
  }
}

public protocol CatalogRepository: Sendable {
  func mediaSummaries(query: MediaQuery) async throws -> CatalogPage<MediaSummary>
  func mediaDetails(contentID: ContentID) async throws -> MediaDetails
}

public protocol MediaDetailsRepository: Sendable {
  func details(for contentID: ContentID) async throws -> MediaDetails
}

public protocol EpisodeRepository: Sendable {
  func episodes(for contentID: ContentID) async throws -> [MediaSeason]
}

public protocol PlaybackRepository: Sendable {
  /// Resolve a concrete playback URL for an episode/translation combination.
  func playbackSource(
    for contentID: ContentID,
    episode: EpisodeID?,
    translation: TranslationID?
  ) async throws -> PlaybackSource
}
