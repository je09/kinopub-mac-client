import Foundation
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

/// kino.pub adapter for the provider-neutral Search bookmark capability.
nonisolated struct KinoPubBookmarkFolderMembershipProvider: BookmarkFolderMembershipProviding {
  enum AdapterError: Error {
    case unsupportedContentID(ContentID)
  }

  private let actionsService: any UserActionsService

  init(actionsService: any UserActionsService) {
    self.actionsService = actionsService
  }

  func membership(for contentID: ContentID) async throws -> BookmarkFolderMembership {
    guard contentID.provider == .kinoPub, let numericID = contentID.integerValue else {
      throw AdapterError.unsupportedContentID(contentID)
    }
    async let loadedFolders = actionsService.fetchBookmarks()
    async let loadedMemberships = actionsService.foldersContaining(itemId: numericID)
    let (folders, memberships) = try await (loadedFolders, loadedMemberships)
    return BookmarkFolderMembership(
      folders: folders.map { BookmarkFolder(id: $0.id, title: $0.title) },
      folderIDs: Set(memberships))
  }
}
