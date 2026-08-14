//
//  BookmarkActionModel.swift
//  KinoPubAppleClient
//
//  State and optimistic mutation handling for Search's bookmark sheet.
//

import Foundation
import Combine
import KinoPubDomain

@MainActor
final class BookmarkActionModel: ObservableObject {
  let item: MediaSummary

  @Published private(set) var folders: [BookmarkFolder] = []
  @Published private(set) var inFolders: Set<BookmarkFolderID> = []
  @Published private(set) var isLoading = true
  @Published private(set) var isMutating = false

  private let membershipProvider: any BookmarkFolderMembershipProviding
  private let libraryState: LibraryViewState
  private let errorHandler: ErrorHandler
  private var cancellable: AnyCancellable?

  init(
    item: MediaSummary,
    membershipProvider: any BookmarkFolderMembershipProviding,
    libraryState: LibraryViewState,
    errorHandler: ErrorHandler
  ) {
    self.item = item
    self.membershipProvider = membershipProvider
    self.libraryState = libraryState
    self.errorHandler = errorHandler
    cancellable = libraryState.bookmarkFolderIdsPublisher(itemId: item.id)
      .sink { [weak self] in self?.inFolders = $0 }
  }

  func load() async {
    isLoading = true
    defer { isLoading = false }
    do {
      let membership = try await membershipProvider.membership(for: item.id)
      folders = membership.folders
      inFolders = membership.folderIDs
      await libraryState.reconcileBookmarkMembership(
        itemId: item.id,
        folderIds: Array(membership.folderIDs))
    } catch is CancellationError {
      return
    } catch {
      errorHandler.setError(error)
    }
  }

  func toggleFolder(_ folderID: BookmarkFolderID) {
    let wasInFolder = inFolders.contains(folderID)
    setFolder(folderID, selected: !wasInFolder)

    Task {
      do {
        try await libraryState.setBookmark(itemId: item.id, folderId: folderID, isOn: !wasInFolder)
      } catch is CancellationError {
        setFolder(folderID, selected: wasInFolder)
      } catch {
        setFolder(folderID, selected: wasInFolder)
        errorHandler.setError(error)
      }
    }
  }

  func toggleWatchlist() async -> Bool {
    guard !isMutating else { return false }
    isMutating = true
    defer { isMutating = false }

    let previous = libraryState.inWatchlist(itemId: item.id) ?? false
    let target = !previous
    do {
      try await libraryState.setWatchlist(itemId: item.id, value: target)
      return true
    } catch is CancellationError {
      return false
    } catch {
      errorHandler.setError(error)
      return false
    }
  }

  private func setFolder(_ folderID: BookmarkFolderID, selected: Bool) {
    if selected {
      inFolders.insert(folderID)
    } else {
      inFolders.remove(folderID)
    }
  }
}
