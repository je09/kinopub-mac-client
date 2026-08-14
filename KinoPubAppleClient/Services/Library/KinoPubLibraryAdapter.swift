import Foundation
@preconcurrency import KinoPubBackend
import KinoPubDomain

struct BookmarkFolder: Identifiable, Equatable, Sendable {
  let id: Int
  let title: String
}

struct BookmarkFolderMembership: Equatable, Sendable {
  let folders: [BookmarkFolder]
  let folderIDs: Set<Int>
}

nonisolated protocol BookmarkFolderMembershipProviding: Sendable {
  func membership(for contentID: ContentID) async throws -> BookmarkFolderMembership
}

/// Transitional folder-session capability while bookmark screens still render the legacy DTO.
nonisolated protocol BookmarkFolderSessionProviding: Sendable {
  func fetchFolders() async throws -> [Bookmark]
  func createFolder(title: String) async throws -> Int
  func removeFolder(id: Int) async throws
}

/// All kino.pub library transport behavior lives in this adapter. The local repository and
/// Presentation depend only on provider-neutral capabilities.
nonisolated struct KinoPubLibraryAdapter:
  LibrarySynchronizing,
  BookmarkFolderMembershipProviding,
  BookmarkFolderSessionProviding
{
  enum AdapterError: Error {
    case unsupportedContentID(ContentID)
    case unsupportedFolderID(BookmarkFolderID)
    case unsupportedEpisode(LibraryEpisodeLocator)
  }

  private let actionsService: any UserActionsService

  init(actionsService: any UserActionsService) {
    self.actionsService = actionsService
  }

  func synchronize(
    _ mutation: LibraryMutation,
    for contentID: ContentID
  ) async throws -> LibrarySynchronizationResult {
    let numericID = try kinoPubContentID(contentID)
    switch mutation {
    case .bookmark(let folderID, let isOn):
      guard folderID.provider == .kinoPub, let numericFolderID = folderID.integerValue else {
        throw AdapterError.unsupportedFolderID(folderID)
      }
      try await actionsService.setBookmark(
        itemId: numericID,
        folderId: numericFolderID,
        isOn: isOn)
      return .committed
    case .watchlist:
      try await actionsService.toggleWatchlist(id: numericID)
      return .committed
    case .movieWatched:
      try await actionsService.toggleWatching(id: numericID, video: nil, season: nil)
      return .committed
    case .episodeWatched(let locator, _):
      guard locator.id.provider == .kinoPub,
            let assetID = locator.providerAssetID.flatMap(Int.init),
            let season = locator.seasonNumber
      else { throw AdapterError.unsupportedEpisode(locator) }
      try await actionsService.toggleWatching(id: numericID, video: assetID, season: season)
      return .committed
    case .vote(let isPositive):
      let result = try await actionsService.vote(id: numericID, like: isPositive ? 1 : 0)
      return .voteCommitted(ContentVoteResult(
        voted: result.voted,
        positive: result.positive,
        negative: result.negative))
    }
  }

  func membership(for contentID: ContentID) async throws -> BookmarkFolderMembership {
    let numericID = try kinoPubContentID(contentID)
    async let loadedFolders = actionsService.fetchBookmarks()
    async let loadedMemberships = actionsService.foldersContaining(itemId: numericID)
    let (folders, memberships) = try await (loadedFolders, loadedMemberships)
    return BookmarkFolderMembership(
      folders: folders.map { BookmarkFolder(id: $0.id, title: $0.title) },
      folderIDs: Set(memberships))
  }

  func fetchFolders() async throws -> [Bookmark] {
    try await actionsService.fetchBookmarks()
  }

  func createFolder(title: String) async throws -> Int {
    try await actionsService.createBookmarkFolder(title: title)
  }

  func removeFolder(id: Int) async throws {
    try await actionsService.removeBookmarkFolder(id: id)
  }

  private func kinoPubContentID(_ contentID: ContentID) throws -> Int {
    guard contentID.provider == .kinoPub, let numericID = contentID.integerValue else {
      throw AdapterError.unsupportedContentID(contentID)
    }
    return numericID
  }
}
