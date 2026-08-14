//
//  BookmarksView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 22.07.2023.
//

import SwiftUI
import KinoPubBackend
import KinoPubUI

struct BookmarksView: View {
  @EnvironmentObject var navigationState: NavigationState
  @EnvironmentObject var authState: AuthState
  @EnvironmentObject var errorHandler: ErrorHandler
  @EnvironmentObject private var libraryState: LibraryViewState
  @StateObject private var catalog: BookmarksCatalog
  @Environment(\.sectionEmbedded) private var sectionEmbedded
  @State private var folderToRename: Bookmark?
  @State private var renameTitle = ""
  
  init(catalog: @autoclosure @escaping () -> BookmarksCatalog) {
    _catalog = StateObject(wrappedValue: catalog())
  }
  
  var body: some View {
    if sectionEmbedded {
      sectionContent
    } else {
      NavigationStack(path: $navigationState.bookmarksRoutes) {
        sectionContent.routeDestinations()
      }
    }
  }
  
  private var sectionContent: some View {
    bookmarksList
      .kinoScreen("Bookmarks".localized)
      .refreshable(action: catalog.refresh)
      .handleError(state: $errorHandler.state)
      .onAppear { catalog.refreshOnAppear() }
      .onChange(of: navigationState.bookmarksRoutes.isEmpty) { isAtRoot in
        if isAtRoot { catalog.refreshOnAppear() }
      }
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button {
            Task { await catalog.refresh() }
          } label: {
            Image(systemName: "arrow.clockwise")
          }
          .help("Refresh".localized)
          .accessibilityLabel("Refresh".localized)
        }
      }
      .alert("Rename folder".localized, isPresented: Binding(
        get: { folderToRename != nil },
        set: { if !$0 { folderToRename = nil } }
      )) {
        TextField("Folder name".localized, text: $renameTitle)
        Button("Cancel".localized, role: .cancel) { folderToRename = nil }
        Button("Rename".localized) {
          guard let folder = folderToRename else { return }
          folderToRename = nil
          Task { await catalog.rename(folder, to: renameTitle) }
        }
        .disabled(renameTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
  }
  
  var bookmarksList: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 28) {
        ForEach(catalog.items) { bookmark in
          MediaShelf(
            title: bookmark.title,
            onHeaderTap: {
              if let folder = bookmark.libraryFolder {
                navigationState.bookmarksRoutes.append(Route.bookmarkFolder(folder))
              }
            }
          ) {
            if let items = catalog.folderItems[bookmark.id] {
              ForEach(items) { item in
                NavigationLink(value: MediaRoute.content(for: item)) {
                  PosterCard(
                    imageURL: item.posters.medium,
                    title: item.localizedTitle,
                    imdbRating: item.imdbRating,
                    kinopoiskRating: item.kinopoiskRating
                  )
                  .overlay(alignment: .topTrailing) { MediaCardStatusBadge(item: item) }
                }
                .buttonStyle(.plain)
                .contextMenu {
                  mediaActions(item, currentFolder: bookmark)
                }
              }
            } else {
              // Loading placeholder shelf.
              ForEach(0..<4, id: \.self) { _ in
                PosterCard.placeholder()
              }
            }
          }
          .contextMenu {
            Button {
              renameTitle = bookmark.title
              folderToRename = bookmark
            } label: {
              Label("Rename folder".localized, systemImage: "pencil")
            }
          }
        }
      }
      .padding(.vertical, 16)
    }
    .background(Color.KinoPub.background)
  }

  @ViewBuilder
  private func mediaActions(_ item: MediaItem, currentFolder: Bookmark) -> some View {
    Button(role: .destructive) {
      Task { await catalog.remove(item, from: currentFolder) }
    } label: {
      Label("Remove from folder".localized, systemImage: "bookmark.slash")
    }

    Divider()
    ForEach(libraryState.bookmarkFolders.filter { $0.id != currentFolder.id }) { folder in
      let selected = libraryState.isBookmarked(itemId: item.id, folderId: folder.id)
      Button {
        Task { try? await libraryState.setBookmark(itemId: item.id, folderId: folder.id, isOn: !selected) }
      } label: {
        Label(folder.title, systemImage: selected ? "checkmark" : "folder")
      }
    }

    Divider()
    Button {
      Task { try? await libraryState.toggleWatchlist(itemId: item.id) }
    } label: {
      Label(
        (libraryState.inWatchlist(itemId: item.id) ?? item.inWatchlist == true)
          ? "Remove from Watching" : "Add to Watching",
        systemImage: "play.rectangle.on.rectangle")
    }

    if !item.isSeries {
      let watched = libraryState.movieWatched(
        itemId: item.id, serverWatched: item.videos?.first?.isWatched ?? false)
      Button {
        Task { try? await libraryState.setMovieWatched(itemId: item.id, value: !watched) }
      } label: {
        Label(watched ? "Mark as Unwatched" : "Mark as Watched",
              systemImage: watched ? "eye.slash" : "checkmark.circle")
      }
    }
  }
}

struct BookmarksView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return BookmarksView(catalog: dependencies.featureFactories.library.makeBookmarksCatalog())
      .appPreviewEnvironment(dependencies)
  }
}
