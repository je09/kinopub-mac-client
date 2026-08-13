//
//  HistoryView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import SwiftUI
import KinoPubUI
import KinoPubBackend

struct HistoryView: View {
  @EnvironmentObject var navigationState: NavigationState
  @EnvironmentObject var authState: AuthState
  @EnvironmentObject var errorHandler: ErrorHandler
  @EnvironmentObject private var libraryState: LibraryViewState
  @StateObject private var catalog: HistoryModel
  @Environment(\.sectionEmbedded) private var sectionEmbedded
  
  init(catalog: @autoclosure @escaping () -> HistoryModel) {
    _catalog = StateObject(wrappedValue: catalog())
  }
  
  var body: some View {
    if sectionEmbedded {
      sectionContent
    } else {
      NavigationStack(path: $navigationState.historyRoutes) {
        sectionContent.routeDestinations()
      }
    }
  }

  private var sectionContent: some View {
    historyList
      .kinoScreen("History".localized)
      .handleError(state: $errorHandler.state)
      .toast(message: $catalog.toastMessage)
      .onAppear { catalog.refreshOnAppear() }
      .onChange(of: navigationState.historyRoutes.isEmpty) { isAtRoot in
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
  }
  
  // MARK: - Filter tabs
  
  var filterTabs: some View {
    FilterChipBar(
      items: filterItems,
      selection: Binding(
        get: { catalog.selectedType?.rawValue ?? "all" },
        set: { catalog.selectedType = $0 == "all" ? nil : MediaType(rawValue: $0) }
      ))
  }
  
  private var filterItems: [FilterChipItem] {
    [FilterChipItem(id: "all", title: "All".localized)]
    + catalog.availableTypes.map { FilterChipItem(id: $0.rawValue, title: $0.title.localized) }
  }
  
  // MARK: - History list
  
  var historyList: some View {
    GeometryReader { geometryProxy in
      if catalog.isLoadingSkeleton {
        skeletonList(width: geometryProxy.size.width)
      } else if catalog.groupedSections.isEmpty {
        emptyHistory(height: geometryProxy.size.height)
      } else {
        groupedList(width: geometryProxy.size.width)
      }
    }
  }
  
  func skeletonList(width: CGFloat) -> some View {
    ContentItemsListView(
      width: width, items: $catalog.items,
      onLoadMoreContent: { _ in
      },
      onRefresh: {
        await catalog.refresh()
      },
      navigationLinkProvider: { item in
        RouteLinkProvider().link(for: item)
      }, statusOverlay: { MediaCardStatusBadge(item: $0) })
  }
  
  func groupedList(width: CGFloat) -> some View {
    ScrollView {
      // Chips scroll with the content so the large title collapses.
      if !catalog.availableTypes.isEmpty {
        filterTabs
          .padding(.bottom, 4)
      }
      LazyVStack(spacing: 24, pinnedViews: [.sectionHeaders]) {
        ForEach(catalog.groupedSections) { section in
          Section {
            LazyVGrid(columns: gridLayout(width: width), spacing: 24) {
              ForEach(section.items, id: \.uniqueID) { historyItem in
                NavigationLink(value: RouteLinkProvider().link(for: historyItem.item)) {
                  HistoryItemCell(historyItem: historyItem)
                    .onAppear {
                      catalog.loadMoreContent(after: historyItem.item)
                    }
                }
                .buttonStyle(.plain)
                .contextMenu { historyActions(historyItem) }
              }
            }
            .padding(.horizontal, 20)
          } header: {
            sectionHeader(section.title)
          }
        }
      }
      .padding(.top, 8)
    }
    .refreshable {
      await catalog.refresh()
    }
  }
  
  @ViewBuilder
  private func historyActions(_ historyItem: HistoryItem) -> some View {
    let item = historyItem.item
    ForEach(libraryState.bookmarkFolders) { folder in
      let selected = libraryState.isBookmarked(itemId: item.id, folderId: folder.id)
      Button {
        Task { try? await libraryState.setBookmark(itemId: item.id, folderId: folder.id, isOn: !selected) }
      } label: {
        Label(folder.title, systemImage: selected ? "checkmark" : "folder")
      }
    }

    Button {
      Task { try? await libraryState.toggleWatchlist(itemId: item.id) }
    } label: {
      Label("Toggle Watching", systemImage: "play.rectangle.on.rectangle")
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

    Divider()
    Button(role: .destructive) {
      catalog.removeFromHistory(historyItem)
    } label: {
      Label("Remove from history".localized, systemImage: "trash")
    }
  }

  func sectionHeader(_ title: String) -> some View {
    HStack {
      Text(title)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(Color.KinoPub.text)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .glassCapsule()
      Spacer()
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 6)
  }
  
  func emptyHistory(height: CGFloat) -> some View {
    ScrollView {
      EmptyStateView(systemImage: "clock.arrow.circlepath", title: "No history yet".localized)
        .frame(maxWidth: .infinity)
        .frame(minHeight: max(height, 320))
    }
    .refreshable { await catalog.refresh() }
  }
  
  func gridLayout(width: CGFloat) -> [GridItem] {
    PosterGridLayout.columns(width: width, horizontalPadding: 20)
  }
}

// MARK: - Cell

/// Lightweight history grid cell mirroring the look of the shared content cell
/// (poster + localized/original titles). Built in-app because the shared
/// `ContentItemView` initializer is not public.
struct HistoryItemCell: View {
  let historyItem: HistoryItem
  
  private var mediaItem: MediaItem { historyItem.item }
  
  var body: some View {
    VStack(alignment: .center, spacing: 8) {
      Color.KinoPub.skeleton
        .aspectRatio(2.0 / 3.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .overlay {
          CachedAsyncImage(url: URL(string: mediaItem.posters.medium)) { image in
            image
              .resizable()
              .renderingMode(.original)
              .aspectRatio(contentMode: .fill)
          } placeholder: {
            Color.KinoPub.skeleton
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
      
      VStack(alignment: .center, spacing: 2) {
        Text(mediaItem.localizedTitle)
          .lineLimit(1)
          .font(.system(size: 16.0, weight: .medium))
          .foregroundStyle(Color.KinoPub.text)
        // For series, show the watched season/episode; otherwise the original title.
        Group {
          if let subtitle = historyItem.episodeSubtitle {
            Text(subtitle)
          } else {
            Text(mediaItem.originalTitle)
          }
        }
        .lineLimit(1)
        .font(.system(size: 14.0, weight: .medium))
        .foregroundStyle(Color.KinoPub.subtitle)
      }
      .padding(.horizontal, 8)
    }
    .background(Color.clear)
  }
}

struct HistoryView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return HistoryView(catalog: dependencies.featureFactories.library.makeHistoryModel())
      .appPreviewEnvironment(dependencies)
  }
}
