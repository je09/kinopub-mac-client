import Foundation

public struct LibraryFolder: Equatable, Hashable, Identifiable, Sendable {
  public let id: BookmarkFolderID
  public let title: String
  public let itemCount: Int?

  public init?(id: BookmarkFolderID, title: String, itemCount: Int? = nil) {
    let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalizedTitle.isEmpty, itemCount.map({ $0 >= 0 }) ?? true else { return nil }
    self.id = id
    self.title = normalizedTitle
    self.itemCount = itemCount
  }
}

public struct LibraryItemState: Equatable, Sendable {
  public let contentID: ContentID
  public let bookmarkFolderIDs: Set<BookmarkFolderID>
  public let inWatchlist: Bool?
  public let watched: Bool?

  public init(
    contentID: ContentID,
    bookmarkFolderIDs: Set<BookmarkFolderID> = [],
    inWatchlist: Bool? = nil,
    watched: Bool? = nil
  ) {
    self.contentID = contentID
    self.bookmarkFolderIDs = bookmarkFolderIDs
    self.inWatchlist = inWatchlist
    self.watched = watched
  }
}

/// Provider-neutral episode coordinates. `providerAssetID` carries an opaque playback asset key
/// when a provider's mutation endpoint cannot address an episode by `EpisodeID` alone.
public struct LibraryEpisodeLocator: Equatable, Hashable, Sendable {
  public let id: EpisodeID
  public let seasonNumber: Int?
  public let providerAssetID: String?

  public init(id: EpisodeID, seasonNumber: Int? = nil, providerAssetID: String? = nil) {
    self.id = id
    self.seasonNumber = seasonNumber
    self.providerAssetID = providerAssetID
  }
}

public enum LibraryMutation: Equatable, Sendable {
  case bookmark(folderID: BookmarkFolderID, isOn: Bool)
  case watchlist(isOn: Bool)
  case movieWatched(isWatched: Bool)
  case episodeWatched(locator: LibraryEpisodeLocator, isWatched: Bool)
  case vote(isPositive: Bool)
}

public struct ContentVoteResult: Equatable, Sendable {
  public let voted: Bool
  public let positive: String?
  public let negative: String?

  public init(voted: Bool, positive: String?, negative: String?) {
    self.voted = voted
    self.positive = positive
    self.negative = negative
  }
}

public enum LibrarySynchronizationResult: Equatable, Sendable {
  case committed
  case voteCommitted(ContentVoteResult)
}

public protocol LibraryReading: Sendable {
  func state(for contentID: ContentID) async -> LibraryItemState
}

public protocol LibraryMutating: Sendable {
  func apply(_ mutation: LibraryMutation, to contentID: ContentID) async throws
}

/// Remote synchronization capability. Implementations belong to provider data adapters; local
/// library ownership and optimistic state remain independent of transport behavior.
public protocol LibrarySynchronizing: Sendable {
  func synchronize(
    _ mutation: LibraryMutation,
    for contentID: ContentID
  ) async throws -> LibrarySynchronizationResult
}

/// Fetches the media summaries inside one bookmark folder (provider-neutral).
public protocol BookmarkFolderItemsRepository: Sendable {
  func items(in folderID: BookmarkFolderID) async throws -> [MediaSummary]
}
