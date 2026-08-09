//
//  BookmarkActionModel.swift
//  KinoPubAppleClient
//
//  State and optimistic mutation handling for Search's bookmark sheet.
//

import Foundation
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
  private let libraryState: MediaLibraryStore
  private let errorHandler: ErrorHandler

  init(
    item: MediaSummary,
    actionsService: UserActionsService,
    libraryState: MediaLibraryStore,
    errorHandler: ErrorHandler
  ) {
    self.item = item
    self.actionsService = actionsService
    self.libraryState = libraryState
    self.errorHandler = errorHandler
  }

  func load() async {
    isLoading = true
    defer { isLoading = false }
    do {
      async let loadedFolders = actionsService.fetchBookmarks()
      async let memberships = actionsService.foldersContaining(itemId: item.id)
      let rawFolders = try await loadedFolders
      let rawMemberships = try await memberships
      folders = rawFolders.map { BookmarkFolder(id: $0.id, title: $0.title) }
      inFolders = Set(rawMemberships)
    } catch is CancellationError {
      return
    } catch {
      errorHandler.setError(error)
    }
  }

  func toggleFolder(_ folderID: Int) {
    let wasInFolder = inFolders.contains(folderID)
    setFolder(folderID, selected: !wasInFolder)
    libraryState.setBookmark(itemId: item.id, folderId: folderID, isOn: !wasInFolder)

    Task {
      do {
        try await actionsService.toggleBookmark(itemId: item.id, folderId: folderID)
      } catch is CancellationError {
        setFolder(folderID, selected: wasInFolder)
        libraryState.setBookmark(itemId: item.id, folderId: folderID, isOn: wasInFolder)
      } catch {
        setFolder(folderID, selected: wasInFolder)
        libraryState.setBookmark(itemId: item.id, folderId: folderID, isOn: wasInFolder)
        errorHandler.setError(error)
      }
    }
  }

  func toggleWatchlist() async -> Bool {
    guard !isMutating else { return false }
    isMutating = true
    defer { isMutating = false }

    let previous = libraryState.inWatchlist(itemId: item.id) ?? false
    libraryState.setWatchlist(itemId: item.id, value: !previous)
    do {
      try await actionsService.toggleWatchlist(id: item.id)
      return true
    } catch is CancellationError {
      libraryState.setWatchlist(itemId: item.id, value: previous)
      return false
    } catch {
      libraryState.setWatchlist(itemId: item.id, value: previous)
      errorHandler.setError(error)
      return false
    }
  }

  private func setFolder(_ folderID: Int, selected: Bool) {
    if selected {
      inFolders.insert(folderID)
    } else {
      inFolders.remove(folderID)
    }
  }
}
