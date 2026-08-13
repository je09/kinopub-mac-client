//
//  BookmarkModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 6.08.2023.
//

import Foundation
import KinoPubBackend
import KinoPubUI
import OSLog
import KinoPubLogging

/// Client-side sort options for a single bookmark folder. Mirrors the web "Сортировка".
enum BookmarkSort: CaseIterable, Identifiable {
  case added
  case title
  case year
  case imdb
  case kinopoisk
  
  var id: Self { self }
  
  var title: String {
    switch self {
    case .added: return "Added".localized
    case .title: return "Title".localized
    case .year: return "Year".localized
    case .imdb: return "IMDb".localized
    case .kinopoisk: return "Kinopoisk".localized
    }
  }
}

@MainActor
class BookmarkModel: ObservableObject {
  
  private let contentService: VideoContentService
  private let errorHandler: ErrorHandler
  private let libraryState: LibraryViewState
  
  public var bookmark: Bookmark
  @Published public var items: [MediaItem] = MediaItem.skeletonMock()
  @Published public var toastMessage: ToastMessage?
  @Published public var sort: BookmarkSort = .added
  /// Latest folder title (kept in sync after a rename so the nav bar updates).
  @Published public var title: String
  
  init(
    bookmark: Bookmark,
    itemsService: VideoContentService,
    libraryState: LibraryViewState,
    errorHandler: ErrorHandler
  ) {
    self.contentService = itemsService
    self.libraryState = libraryState
    self.bookmark = bookmark
    self.title = bookmark.title
    self.errorHandler = errorHandler
  }
  
  /// Items rendered by the view, sorted client-side according to `sort`.
  /// `added` keeps the server order (default).
  var sortedItems: [MediaItem] {
    switch sort {
    case .added:
      return items
    case .title:
      return items.sorted { $0.localizedTitle.localizedCaseInsensitiveCompare($1.localizedTitle) == .orderedAscending }
    case .year:
      return items.sorted { $0.year > $1.year }
    case .imdb:
      return items.sorted { ($0.imdbRating ?? 0) > ($1.imdbRating ?? 0) }
    case .kinopoisk:
      return items.sorted { ($0.kinopoiskRating ?? 0) > ($1.kinopoiskRating ?? 0) }
    }
  }
  
  func fetchItems() async {
    do {
      items = try await contentService.fetchBookmarkItems(id: "\(bookmark.id)").items
      await libraryState.reconcileBookmarkFolder(
        folderId: bookmark.id,
        itemIds: items.map(\.id))
    } catch {
      Logger.app.debug("fetch bookmark items error: \(error)")
      errorHandler.setError(error)
    }
  }
  
  func refresh() async {
    items = MediaItem.skeletonMock()
    Logger.app.debug("refetch bookmark items")
    await fetchItems()
  }
  
  /// Remove a single item from this folder (toggle-item against the folder). Optimistically drops
  /// it from the list and syncs the shared library state so other screens update too.
  func removeFromFolder(_ item: MediaItem) async {
    let previous = items
    items.removeAll { $0.id == item.id }  // optimistic
    do {
      try await libraryState.setBookmark(itemId: item.id, folderId: bookmark.id, isOn: false)
      toastMessage = .info(String.localizedStringWithFormat("Removed from %@".localized, bookmark.title))
    } catch is CancellationError {
      items = previous  // revert
    } catch {
      items = previous  // revert
      Logger.app.debug("remove from folder error: \(error)")
      errorHandler.setError(error)
    }
  }
  
  /// Delete the folder. Returns true on success so the view can dismiss back to the folders list.
  func rename(to newTitle: String) async -> Bool {
    let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed != title else { return false }
    do {
      let folderItems: [MediaItem]
      if items.contains(where: { $0.skeleton == true }) {
        folderItems = try await contentService.fetchBookmarkItems(id: "\(bookmark.id)").items
      } else {
        folderItems = items
      }
      let newID = try await libraryState.renameBookmarkFolder(
        id: bookmark.id, title: trimmed, itemIds: folderItems.map(\.id))
      bookmark = Bookmark(
        id: newID, title: trimmed, views: bookmark.views, count: bookmark.count,
        created: bookmark.created, updated: bookmark.updated)
      title = trimmed
      toastMessage = .success("Folder renamed".localized)
      return true
    } catch {
      Logger.app.debug("rename bookmark folder error: \(error)")
      errorHandler.setError(error)
      return false
    }
  }

  func delete() async -> Bool {
    do {
      try await libraryState.removeBookmarkFolder(id: bookmark.id)
      return true
    } catch {
      Logger.app.debug("remove bookmark folder error: \(error)")
      errorHandler.setError(error)
      return false
    }
  }
  
}
