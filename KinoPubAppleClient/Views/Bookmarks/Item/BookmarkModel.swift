//
//  BookmarkModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 6.08.2023.
//

import Foundation
import KinoPubDomain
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
  
  private let bookmarkItemsRepository: any BookmarkFolderItemsRepository
  private let errorHandler: ErrorHandler
  private let libraryState: LibraryViewState
  /// Last-known folder contents (cache-first: shown instantly, refreshed in the background).
  private let pageCache: BookmarkPageCache?
  
  public var folder: LibraryFolder
  @Published public var items: [MediaSummary] = MediaSummary.skeletonMock()
  @Published public var toastMessage: ToastMessage?
  @Published public var sort: BookmarkSort = .added
  /// Latest folder title (kept in sync after a rename so the nav bar updates).
  @Published public var title: String
  
  init(
    folder: LibraryFolder,
    bookmarkItemsRepository: any BookmarkFolderItemsRepository,
    libraryState: LibraryViewState,
    errorHandler: ErrorHandler,
    pageCache: BookmarkPageCache? = nil
  ) {
    self.bookmarkItemsRepository = bookmarkItemsRepository
    self.libraryState = libraryState
    self.folder = folder
    self.title = folder.title
    self.errorHandler = errorHandler
    self.pageCache = pageCache
    // Cache-first at construction: the screen opens with the last-known contents instead of the
    // skeleton, so navigating back from a media page never flickers. The network refresh in
    // `fetchItems` overwrites the cache in the background.
    if let cached = pageCache?.load(folder: folder), !cached.isEmpty {
      items = cached
    }
  }
  
  /// Items rendered by the view, sorted client-side according to `sort`.
  /// `added` keeps the server order (default).
  var sortedItems: [MediaSummary] {
    switch sort {
    case .added:
      return items
    case .title:
      return items.sorted { $0.localizedTitle.localizedCaseInsensitiveCompare($1.localizedTitle) == .orderedAscending }
    case .year:
      return items.sorted { ($0.year ?? 0) > ($1.year ?? 0) }
    case .imdb:
      return items.sorted { ($0.imdbRating ?? 0) > ($1.imdbRating ?? 0) }
    case .kinopoisk:
      return items.sorted { ($0.kinopoiskRating ?? 0) > ($1.kinopoiskRating ?? 0) }
    }
  }
  
  func fetchItems() async {
    // Cache-first: show the last-known contents instantly (no skeleton flicker when navigating
    // back); the network refresh below overwrites them.
    if let cached = pageCache?.load(folder: folder), !cached.isEmpty {
      items = cached
    }
    do {
      // Defensive dedup: provider lists (e.g. Anime365 favorites) may repeat an entry, and
      // SwiftUI grids crash on duplicate ids.
      items = Self.deduplicated(try await bookmarkItemsRepository.items(in: folder.id))
      await pageCache?.save(folder: folder, items: items)
      await libraryState.reconcileBookmarkFolder(
        folderId: folder.id,
        itemIds: items.map(\.id))
    } catch {
      Logger.app.debug("fetch bookmark items error: \(error)")
      errorHandler.setError(error)
    }
  }
  
  func refresh() async {
    items = MediaSummary.skeletonMock()
    Logger.app.debug("refetch bookmark items")
    await fetchItems()
  }

  private static func deduplicated(_ items: [MediaSummary]) -> [MediaSummary] {
    var seen = Set<ContentID>()
    return items.filter { seen.insert($0.id).inserted }
  }
  
  /// Remove a single item from this folder (toggle-item against the folder). Optimistically drops
  /// it from the list and syncs the shared library state so other screens update too.
  func removeFromFolder(_ item: MediaSummary) async {
    let previous = items
    items.removeAll { $0.id == item.id }  // optimistic
    do {
      try await libraryState.setBookmark(itemId: item.id, folderId: folder.id, isOn: false)
      toastMessage = .info(String.localizedStringWithFormat("Removed from %@".localized, folder.title))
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
      let folderItems: [MediaSummary]
      if items.contains(where: \.isSkeleton) {
        folderItems = try await bookmarkItemsRepository.items(in: folder.id)
      } else {
        folderItems = items
      }
      let newID = try await libraryState.renameBookmarkFolder(
        id: folder.id, title: trimmed, itemIds: folderItems.map(\.id))
      guard let renamed = LibraryFolder(id: newID, title: trimmed) else { return false }
      folder = renamed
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
      try await libraryState.removeBookmarkFolder(id: folder.id)
      return true
    } catch {
      Logger.app.debug("remove bookmark folder error: \(error)")
      errorHandler.setError(error)
      return false
    }
  }
  
}
