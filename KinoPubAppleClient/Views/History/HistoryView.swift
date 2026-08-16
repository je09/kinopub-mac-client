//
//  HistoryView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import SwiftUI
import KinoPubDomain
import KinoPubUI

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
        get: { catalog.selectedKind?.rawValue ?? "all" },
        set: { catalog.selectedKind = $0 == "all" ? nil : MediaKind(rawType: $0) }
      ))
  }
  
  private var filterItems: [FilterChipItem] {
    [FilterChipItem(id: "all", title: "All".localized)]
    + catalog.availableKinds.map { FilterChipItem(id: $0.rawValue, title: $0.title.localized) }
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
      width: width,
      items: $catalog.entries,
      onLoadMoreContent: { _ in },
      onRefresh: { await catalog.refresh() },
      navigationLinkProvider: { MediaRoute.content(forID: $0.contentID.integerValue ?? 0) },
      statusOverlay: { _ in EmptyView() })
  }
  
  func groupedList(width: CGFloat) -> some View {
    ScrollView {
      // Chips scroll with the content so the large title collapses.
      if !catalog.availableKinds.isEmpty {
        filterTabs
          .padding(.bottom, 4)
      }
      LazyVStack(spacing: 24, pinnedViews: [.sectionHeaders]) {
        ForEach(catalog.groupedSections) { section in
          Section {
            LazyVGrid(columns: gridLayout(width: width), spacing: 24) {
              ForEach(section.items, id: \.uniqueID) { historyItem in
                NavigationLink(value: Route.content(historyItem.contentID)) {
                  HistoryItemCell(historyItem: historyItem)
                    .onAppear {
                      catalog.loadMoreContent(after: historyItem)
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
  private func historyActions(_ historyItem: HistoryEntry) -> some View {
    let contentID = historyItem.contentID
    ForEach(libraryState.bookmarkFolders) { folder in
      if let folderID = BookmarkFolderID(provider: contentID.provider, integerValue: folder.id) {
        let selected = libraryState.isBookmarked(itemId: contentID, folderId: folderID)
        Button {
          Task {
            try? await libraryState.setBookmark(
              itemId: contentID, folderId: folderID, isOn: !selected)
          }
        } label: {
          Label(folder.title, systemImage: selected ? "checkmark" : "folder")
        }
      }
    }

    Button {
      Task { try? await libraryState.toggleWatchlist(itemId: contentID) }
    } label: {
      Label("Toggle Watching", systemImage: "play.rectangle.on.rectangle")
    }

    if !historyItem.kind.isSeries {
      let watched = libraryState.movieWatched(
        itemId: contentID,
        serverWatched: false)
      Button {
        Task { try? await libraryState.setMovieWatched(itemId: contentID, value: !watched) }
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

// MARK: - ContentItemPresentable (skeleton grid reuse)

extension HistoryEntry: ContentItemPresentable {
  public var contentPosterURL: URL? { posterURL }
  public var contentTitle: String { localizedTitle }
  public var contentSubtitle: String { originalTitle }
  public var contentIMDbRating: Double? { nil }
  public var contentKinopoiskRating: Double? { nil }

  public var contentMalRating: Double? { nil }
  public var isContentPlaceholder: Bool { isPlaceholder }
}

// MARK: - Cell

/// Lightweight history grid cell mirroring the look of the shared content cell
/// (poster + localized/original titles). Renders the provider-neutral entry.
struct HistoryItemCell: View {
  let historyItem: HistoryEntry
  
  var body: some View {
    VStack(alignment: .center, spacing: 8) {
      Color.KinoPub.skeleton
        .aspectRatio(2.0 / 3.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .overlay {
          CachedAsyncImage(url: historyItem.posterURL) { image in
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
        Text(historyItem.localizedTitle)
          .lineLimit(1)
          .font(.system(size: 16.0, weight: .medium))
          .foregroundStyle(Color.KinoPub.text)
        // For series, show the watched season/episode; otherwise the original title.
        Group {
          if let subtitle = historyItem.episodeSubtitle {
            Text(subtitle)
          } else {
            Text(historyItem.originalTitle)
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
