import Foundation
@preconcurrency import KinoPubBackend
import KinoPubDomain

struct BookmarkFolder: Identifiable, Equatable, Sendable {
  let id: BookmarkFolderID
  let title: String
}

struct BookmarkFolderMembership: Equatable, Sendable {
  let folders: [BookmarkFolder]
  let folderIDs: Set<BookmarkFolderID>
}

nonisolated protocol BookmarkFolderMembershipProviding: Sendable {
  func membership(for contentID: ContentID) async throws -> BookmarkFolderMembership
}

/// Transitional folder-session capability while bookmark screens still render the legacy DTO.
nonisolated protocol BookmarkFolderSessionProviding: Sendable {
  func fetchFolders(for providerID: ProviderID) async throws -> [Bookmark]
  func createFolder(title: String, providerID: ProviderID) async throws -> BookmarkFolderID
  func removeFolder(id: BookmarkFolderID) async throws
}

/// All kino.pub library transport behavior lives in this adapter. The local repository and
/// Presentation depend only on provider-neutral capabilities.
nonisolated struct KinoPubLibraryAdapter:
  LibrarySynchronizing,
  BookmarkFolderMembershipProviding,
  BookmarkFolderSessionProviding
{
  enum AdapterError: Error {
    case unsupportedProvider(ProviderID)
    case unsupportedContentID(ContentID)
    case unsupportedFolderID(BookmarkFolderID)
    case invalidNumericFolderID(Int)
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
    // Local-first: the local library is the source of truth; this adapter only mirrors kino.pub.
    // Unsupported providers/folders commit locally without a server call instead of failing.
    guard let numericID = kinoPubContentID(contentID) else { return .committed }
    switch mutation {
    case .bookmark(let folderID, let isOn):
      guard folderID.provider == .kinoPub, let numericFolderID = folderID.integerValue else {
        return .committed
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
      else { return .committed }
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
    guard let numericID = kinoPubContentID(contentID) else {
      return BookmarkFolderMembership(folders: [], folderIDs: [])
    }
    async let loadedFolders = actionsService.fetchBookmarks()
    async let loadedMemberships = actionsService.foldersContaining(itemId: numericID)
    let (folders, memberships) = try await (loadedFolders, loadedMemberships)
    let mappedFolders = folders.compactMap { folder -> BookmarkFolder? in
      guard let id = BookmarkFolderID(provider: contentID.provider, integerValue: folder.id) else {
        return nil
      }
      return BookmarkFolder(id: id, title: folder.title)
    }
    let mappedMemberships = Set(memberships.compactMap {
      BookmarkFolderID(provider: contentID.provider, integerValue: $0)
    })
    guard mappedFolders.count == folders.count, mappedMemberships.count == Set(memberships).count else {
      throw AdapterError.unsupportedContentID(contentID)
    }
    return BookmarkFolderMembership(
      folders: mappedFolders,
      folderIDs: mappedMemberships)
  }

  func fetchFolders(for providerID: ProviderID) async throws -> [Bookmark] {
    guard providerID == .kinoPub else {
      throw AdapterError.unsupportedProvider(providerID)
    }
    return try await actionsService.fetchBookmarks()
  }

  func createFolder(title: String, providerID: ProviderID) async throws -> BookmarkFolderID {
    guard providerID == .kinoPub else {
      throw AdapterError.unsupportedProvider(providerID)
    }
    let numericID = try await actionsService.createBookmarkFolder(title: title)
    guard let folderID = BookmarkFolderID(provider: providerID, integerValue: numericID) else {
      throw AdapterError.invalidNumericFolderID(numericID)
    }
    return folderID
  }

  func removeFolder(id: BookmarkFolderID) async throws {
    guard id.provider == .kinoPub, let numericID = id.integerValue else {
      throw AdapterError.unsupportedFolderID(id)
    }
    try await actionsService.removeBookmarkFolder(id: numericID)
  }

  private func kinoPubContentID(_ contentID: ContentID) -> Int? {
    guard contentID.provider == .kinoPub else { return nil }
    return contentID.integerValue
  }
}
