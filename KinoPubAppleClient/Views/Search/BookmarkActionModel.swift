//
//  BookmarkActionModel.swift
//  KinoPubAppleClient
//
//  State and optimistic mutation handling for Search's bookmark sheet.
//

import Foundation
import Combine
import KinoPubDomain

struct BookmarkFolder: Identifiable, Equatable {
  let id: Int
  let title: String
}

@MainActor
final class BookmarkActionModel: ObservableObject {
  let item: MediaSummary

  @Published private(set) var folders: [BookmarkFolder] = []
  @Published private(set) var inFolders: Set<Int> = []
  @Published private(set) var isLoading = true
  @Published private(set) var isMutating = false

  private let actionsService: UserActionsService
  private let libraryState: LibraryViewState
  private let errorHandler: ErrorHandler
  private var cancellable: AnyCancellable?

  init(
    item: MediaSummary,
    actionsService: UserActionsService,
    libraryState: LibraryViewState,
    errorHandler: ErrorHandler
  ) {
    self.item = item
    self.actionsService = actionsService
    self.libraryState = libraryState
    self.errorHandler = errorHandler
    if let itemID = Self.kinoPubItemID(for: item.id) {
      cancellable = libraryState.bookmarkFolderIdsPublisher(itemId: itemID)
        .sink { [weak self] in self?.inFolders = $0 }
    }
  }

  func load() async {
    isLoading = true
    defer { isLoading = false }
    guard let itemID = Self.kinoPubItemID(for: item.id) else { return }
    do {
      async let loadedFolders = actionsService.fetchBookmarks()
      async let memberships = actionsService.foldersContaining(itemId: itemID)
      let rawFolders = try await loadedFolders
      let rawMemberships = try await memberships
      folders = rawFolders.map { BookmarkFolder(id: $0.id, title: $0.title) }
      inFolders = Set(rawMemberships)
      await libraryState.reconcileBookmarkMembership(itemId: itemID, folderIds: rawMemberships)
    } catch is CancellationError {
      return
    } catch {
      errorHandler.setError(error)
    }
  }

  func toggleFolder(_ folderID: Int) {
    guard let itemID = Self.kinoPubItemID(for: item.id) else { return }
    let wasInFolder = inFolders.contains(folderID)
    setFolder(folderID, selected: !wasInFolder)

    Task {
      do {
        try await libraryState.setBookmark(itemId: itemID, folderId: folderID, isOn: !wasInFolder)
      } catch is CancellationError {
        setFolder(folderID, selected: wasInFolder)
      } catch {
        setFolder(folderID, selected: wasInFolder)
        errorHandler.setError(error)
      }
    }
  }

  func toggleWatchlist() async -> Bool {
    guard !isMutating, let itemID = Self.kinoPubItemID(for: item.id) else { return false }
    isMutating = true
    defer { isMutating = false }

    let previous = libraryState.inWatchlist(itemId: itemID) ?? false
    let target = !previous
    do {
      try await libraryState.setWatchlist(itemId: itemID, value: target)
      return true
    } catch is CancellationError {
      return false
    } catch {
      errorHandler.setError(error)
      return false
    }
  }

  private static func kinoPubItemID(for id: ContentID) -> Int? {
    guard id.provider == .kinoPub else { return nil }
    return id.integerValue
  }

  private func setFolder(_ folderID: Int, selected: Bool) {
    if selected {
      inFolders.insert(folderID)
    } else {
      inFolders.remove(folderID)
    }
  }
}
