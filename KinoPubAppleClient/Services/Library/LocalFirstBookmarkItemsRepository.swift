//
//  LocalFirstBookmarkItemsRepository.swift
//  KinoPubAppleClient
//
//  Bookmark folder items, local-first: the provider's own list (kino.pub server folders) is merged
//  with the local-only memberships (Anime365 items bookmarked into the shared folder session).
//  The local store is the source of truth; the server list is the sync mirror.
//

import Foundation
import KinoPubData
import KinoPubDomain

nonisolated struct LocalFirstBookmarkItemsRepository: BookmarkFolderItemsRepository {
  private let provider: any BookmarkFolderItemsRepository
  private let localItemIDs: @Sendable (BookmarkFolderID) async -> [ContentID]
  private let resolveSummary: @Sendable (ContentID) async -> MediaSummary?

  init(
    provider: any BookmarkFolderItemsRepository,
    localItemIDs: @escaping @Sendable (BookmarkFolderID) async -> [ContentID],
    resolveSummary: @escaping @Sendable (ContentID) async -> MediaSummary?
  ) {
    self.provider = provider
    self.localItemIDs = localItemIDs
    self.resolveSummary = resolveSummary
  }

  func items(in folderID: BookmarkFolderID) async throws -> [MediaSummary] {
    let providerItems = (try? await provider.items(in: folderID)) ?? []
    var seen = Set(providerItems.map(\.id))
    var merged = providerItems
    let localIDs = await localItemIDs(folderID)
    for contentID in localIDs where !seen.contains(contentID) {
      guard let summary = await resolveSummary(contentID) else { continue }
      seen.insert(summary.id)
      merged.append(summary)
    }
    return merged
  }
}
