//
//  BookmarksCatalog.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 28.07.2023.
//

import Foundation
import KinoPubDomain
import OSLog
import KinoPubLogging
import Combine

@MainActor
class BookmarksCatalog: ObservableObject {
  
  private let authState: AuthState
  private let bookmarkItemsRepository: any BookmarkFolderItemsRepository
  private let errorHandler: ErrorHandler
  private let libraryState: LibraryViewState
  private var bag = Set<AnyCancellable>()
  
  @Published public var items: [LibraryFolder] = []
  /// Items per bookmark folder (by folder id), powering the Home-style shelves.
  @Published public var folderItems: [BookmarkFolderID: [MediaSummary]] = [:]
  
  init(
    bookmarkItemsRepository: any BookmarkFolderItemsRepository,
    libraryState: LibraryViewState,
    authState: AuthState,
    errorHandler: ErrorHandler
  ) {
    self.bookmarkItemsRepository = bookmarkItemsRepository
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
        self.items = folders.compactMap(\.libraryFolder)
        let ids = Set(self.items.map(\.id))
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
    items = libraryState.bookmarkFolders.compactMap(\.libraryFolder)
    await loadFolderItems(items)
  }
  
  private func loadFolderItems(_ folders: [LibraryFolder]) async {
    for folder in folders {
      let items = (try? await bookmarkItemsRepository.items(in: folder.id)) ?? []
      // Defensive: the provider list (e.g. Anime365 favorites) may repeat an entry; SwiftUI grids
      // crash on duplicate ids.
      folderItems[folder.id] = Self.deduplicated(items)
    }
  }

  private static func deduplicated(_ items: [MediaSummary]) -> [MediaSummary] {
    var seen = Set<ContentID>()
    return items.filter { seen.insert($0.id).inserted }
  }
  
  func rename(_ folder: LibraryFolder, to newTitle: String) async {
    let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed != folder.title else { return }
    do {
      let loadedItems: [MediaSummary]
      if let cached = folderItems[folder.id] {
        loadedItems = cached
      } else {
        loadedItems = try await bookmarkItemsRepository.items(in: folder.id)
      }
      let replacementID = try await libraryState.renameBookmarkFolder(
        id: folder.id, title: trimmed, itemIds: loadedItems.map(\.id))
      folderItems.removeValue(forKey: folder.id)
      if let renamed = LibraryFolder(id: replacementID, title: trimmed) {
        folderItems[replacementID] = loadedItems
      }
    } catch {
      errorHandler.setError(error)
    }
  }

  func remove(_ item: MediaSummary, from folder: LibraryFolder) async {
    let previous = folderItems[folder.id] ?? []
    folderItems[folder.id]?.removeAll { $0.id == item.id }
    do {
      try await libraryState.setBookmark(itemId: item.id, folderId: folder.id, isOn: false)
    } catch {
      folderItems[folder.id] = previous
      errorHandler.setError(error)
    }
  }

  /// The catalog model survives sidebar switches; reconcile folders and their contents with the
  /// API when Bookmarks becomes visible again. Cache-first: the current contents stay visible
  /// (no skeleton flicker when returning from a media page) and the reload runs in the background.
  func refreshOnAppear() {
    Task {
      await libraryState.reloadBookmarkFolders()
      await fetchItems()
    }
  }

  @Sendable @MainActor
  func refresh() async {
    items = []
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
