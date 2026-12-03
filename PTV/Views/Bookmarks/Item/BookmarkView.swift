//
//  BookmarkView.swift
//  PTV
//

import Foundation
import SwiftUI
import PTVDomain
import PTVUI

struct BookmarkView: View {
  @EnvironmentObject var navigationState: NavigationState
  @EnvironmentObject var errorHandler: ErrorHandler
  @EnvironmentObject private var libraryState: LibraryViewState

  @StateObject private var model: BookmarkModel
  @Environment(\.dismiss) private var dismiss
  
  @State private var showDeleteConfirm = false
  @State private var showRename = false
  @State private var renameTitle = ""
  
  init(model: @autoclosure @escaping () -> BookmarkModel) {
    _model = StateObject(wrappedValue: model())
  }
  
  var body: some View {
    VStack {
      if model.items.isEmpty {
        EmptyStateView(
          systemImage: "bookmark",
          title: "This folder is empty".localized)
      } else {
        listView
      }
    }
    .navigationTitle(model.title)
    .background(Color.PTV.background)
    .toolbar {
#if os(iOS)
      ToolbarItem(placement: .primaryAction) {
        folderActionsMenu
      }
#else
      ToolbarItem(placement: .primaryAction) {
        Button {
          Task { await model.refresh() }
        } label: {
          Image(systemName: "arrow.clockwise")
        }
        .help("Refresh".localized)
        .accessibilityLabel("Refresh".localized)
      }
      ToolbarItem(placement: .primaryAction) { sortMenu }
      ToolbarItem(placement: .primaryAction) { renameButton }
      ToolbarItem(placement: .primaryAction) { deleteButton }
#endif
    }
    .alert("Rename folder".localized, isPresented: $showRename) {
      TextField("Folder name".localized, text: $renameTitle)
      Button("Cancel".localized, role: .cancel) {}
      Button("Rename".localized) {
        Task { _ = await model.rename(to: renameTitle) }
      }
      .disabled(renameTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    .alert("Delete folder".localized, isPresented: $showDeleteConfirm) {
      Button("Cancel".localized, role: .cancel) {}
      Button("Delete".localized, role: .destructive) {
        Task {
          if await model.delete() {
            dismiss()
          }
        }
      }
    } message: {
      Text("This will permanently delete the folder.".localized)
    }
    .onAppear {
      Task { await model.fetchItems() }
    }
    .handleError(state: $errorHandler.state)
    .toast(message: $model.toastMessage)
  }
  
  private var folderActionsMenu: some View {
    Menu {
      Picker("Sort".localized, selection: $model.sort) {
        ForEach(BookmarkSort.allCases) { option in
          Text(option.title).tag(option)
        }
      }
      Button {
        renameTitle = model.title
        showRename = true
      } label: {
        Label("Rename folder".localized, systemImage: "pencil")
      }
      Button(role: .destructive) {
        showDeleteConfirm = true
      } label: {
        Label("Delete folder".localized, systemImage: "trash")
      }
    } label: {
      Image(systemName: "ellipsis.circle")
    }
    .accessibilityLabel("Folder actions".localized)
  }

  var sortMenu: some View {
    Menu {
      Picker("Sort".localized, selection: $model.sort) {
        ForEach(BookmarkSort.allCases) { option in
          Text(option.title).tag(option)
        }
      }
    } label: {
      Image(systemName: "arrow.up.arrow.down")
    }
    .accessibilityLabel("Sort")
    .accessibilityValue(model.sort.title)
  }
  
  var renameButton: some View {
    Button {
      renameTitle = model.title
      showRename = true
    } label: {
      Image(systemName: "pencil")
    }
    .accessibilityLabel("Rename folder".localized)
  }

  var deleteButton: some View {
    Button(role: .destructive) {
      showDeleteConfirm = true
    } label: {
      Image(systemName: "trash")
    }
    .accessibilityLabel("Delete bookmark")
  }
  
  var listView: some View {
    GeometryReader { geometryProxy in
      ContentItemsListView(
        width: geometryProxy.size.width, items: .constant(model.sortedItems),
        onLoadMoreContent: { _ in },
        onRefresh: {
          await model.refresh()
        },
        navigationLinkProvider: { item in
          Route.content(item.id)
        }, statusOverlay: { MediaCardStatusBadge(summary: $0) },
        contextMenu: { item in
          AnyView(mediaActions(item))
        })
    }
  }

  @ViewBuilder
  private func mediaActions(_ item: MediaSummary) -> some View {
    Button(role: .destructive) {
      Task { await model.removeFromFolder(item) }
    } label: {
      Label("Remove from folder".localized, systemImage: "bookmark.slash")
    }

    ForEach(libraryState.bookmarkFolders.filter { $0.id != model.folder.id.integerValue }) { folder in
      if let folderID = BookmarkFolderID(provider: item.id.provider, integerValue: folder.id) {
        let selected = libraryState.isBookmarked(itemId: item.id, folderId: folderID)
        Button {
          Task {
            try? await libraryState.setBookmark(itemId: item.id, folderId: folderID, isOn: !selected)
          }
        } label: {
          Label(folder.title, systemImage: selected ? "checkmark" : "folder")
        }
      }
    }

    Divider()
    Button {
      Task { try? await libraryState.toggleWatchlist(itemId: item.id) }
    } label: {
      Label("Toggle Watching", systemImage: "play.rectangle.on.rectangle")
    }

    if !item.isSeries {
      let watched = libraryState.movieWatched(itemId: item.id, serverWatched: false)
      Button {
        Task { try? await libraryState.setMovieWatched(itemId: item.id, value: !watched) }
      } label: {
        Label(watched ? "Mark as Unwatched" : "Mark as Watched",
              systemImage: watched ? "eye.slash" : "checkmark.circle")
      }
    }
  }
}
