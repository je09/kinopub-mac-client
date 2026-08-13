//
//  BookmarksCatalog.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 28.07.2023.
//

import Foundation
import KinoPubBackend
import OSLog
import KinoPubLogging
import Combine

@MainActor
class BookmarksCatalog: ObservableObject {
  
  private let authState: AuthState
  private let contentService: VideoContentService
  private let errorHandler: ErrorHandler
  private let libraryState: LibraryViewState
  private var bag = Set<AnyCancellable>()
  
  @Published public var items: [Bookmark] = Bookmark.skeletonMock()
  /// Items per bookmark folder (by folder id), powering the Home-style shelves.
  @Published public var folderItems: [Int: [MediaItem]] = [:]
  
  init(
    itemsService: VideoContentService,
    libraryState: LibraryViewState,
    authState: AuthState,
    errorHandler: ErrorHandler
  ) {
    self.contentService = itemsService
    self.libraryState = libraryState
    self.authState = authState
    self.errorHandler = errorHandler
    observeFolderCache()
    // Load on creation, not via the view's `.task` (unreliable in a compact split view / nested stack).
    Task { await fetchItems() }
  }
  
  /// Keep the folder list in sync with the shared cache so a folder deleted on its detail screen
  /// disappears here too (without a manual refresh).
  private func observeFolderCache() {
    libraryState.$bookmarkFolders
      .dropFirst()
      .receive(on: RunLoop.main)
      .sink { [weak self] folders in
        guard let self else { return }
        self.items = folders
        let ids = Set(folders.map { $0.id })
        self.folderItems = self.folderItems.filter { ids.contains($0.key) }
      }
      .store(in: &bag)
  }
  
  func fetchItems() async {
    guard authState.userState == .authorized else {
      subscribeForAuth()
      return
    }
    
    // Folder list comes from the shared session cache (single source of truth across the app);
    // only each folder's contents are fetched here.
    await libraryState.loadBookmarkFoldersIfNeeded()
    let bookmarks = libraryState.bookmarkFolders
    items = bookmarks
    await loadFolderItems(bookmarks)
  }
  
  private func loadFolderItems(_ bookmarks: [Bookmark]) async {
    for bookmark in bookmarks {
      folderItems[bookmark.id] =
        (try? await contentService.fetchBookmarkItems(id: "\(bookmark.id)").items) ?? []
    }
  }
  
  func rename(_ folder: Bookmark, to newTitle: String) async {
    let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed != folder.title else { return }
    do {
      let loadedItems: [MediaItem]
      if let cached = folderItems[folder.id] {
        loadedItems = cached
      } else {
        loadedItems = try await contentService.fetchBookmarkItems(id: "\(folder.id)").items
      }
      let replacementID = try await libraryState.renameBookmarkFolder(
        id: folder.id, title: trimmed, itemIds: loadedItems.map(\.id))
      folderItems.removeValue(forKey: folder.id)
      folderItems[replacementID] = loadedItems
    } catch {
      errorHandler.setError(error)
    }
  }

  func remove(_ item: MediaItem, from folder: Bookmark) async {
    let previous = folderItems[folder.id] ?? []
    folderItems[folder.id]?.removeAll { $0.id == item.id }
    do {
      try await libraryState.setBookmark(itemId: item.id, folderId: folder.id, isOn: false)
    } catch {
      folderItems[folder.id] = previous
      errorHandler.setError(error)
    }
  }

  /// The catalog model survives sidebar switches; always reconcile folders and their contents with
  /// the API when Bookmarks becomes visible again.
  func refreshOnAppear() {
    Task { await refresh() }
  }

  @Sendable @MainActor
  func refresh() async {
    items = Bookmark.skeletonMock()
    folderItems = [:]
    Logger.app.debug("refetch bookmarks")
    // Pull-to-refresh forces a fresh folder list (e.g. after creating/renaming a folder).
    await libraryState.reloadBookmarkFolders()
    await fetchItems()
  }
  
  private func subscribeForAuth() {
    authState.$userState.filter({ $0 == .authorized }).first().sink { [weak self] _ in
      Task {
        await self?.refresh()
      }
    }.store(in: &bag)
  }
  
}
