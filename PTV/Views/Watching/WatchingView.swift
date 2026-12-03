//
//  WatchingView.swift
//  PTV
//

import SwiftUI
import PTVDomain
import PTVUI

struct WatchingView: View {
  @EnvironmentObject var navigationState: NavigationState
  @EnvironmentObject var authState: AuthState
  @EnvironmentObject var errorHandler: ErrorHandler
  @EnvironmentObject private var libraryState: LibraryViewState
  @StateObject private var model: WatchingModel
  // Local path: "New episodes" and "Watching" are two top-level screens — each owns its own
  // navigation stack so they never share one path binding (which would crash on switch).
  @State private var path: [Route] = []
  @Environment(\.sectionEmbedded) private var sectionEmbedded
  
  init(model: @autoclosure @escaping () -> WatchingModel) {
    _model = StateObject(wrappedValue: model())
  }
  
  var body: some View {
    if sectionEmbedded {
      sectionContent
    } else {
      NavigationStack(path: $path) {
        sectionContent.routeDestinations()
      }
    }
  }
  
  private var sectionContent: some View {
    // WidthReader gives the responsive grid the real width; the chips are the first scrolling
    // element so the large title collapses on scroll.
    WidthReader { width in
      ScrollView {
        contentTypePicker
          .padding(.bottom, 4)
        gridBody(width: width)
      }
      .refreshable { await model.refresh() }
    }
    .kinoScreen((model.tab == .newEpisodes ? "New episodes" : "Watching").localized)
    .handleError(state: $errorHandler.state)
    .onAppear { model.refreshOnAppear() }
#if os(macOS)
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button {
          Task { await model.refresh() }
        } label: {
          Image(systemName: "arrow.clockwise")
        }
        .help("Refresh".localized)
        .accessibilityLabel("Refresh".localized)
      }
    }
#endif
  }
  
  @ViewBuilder
  private func gridBody(width: CGFloat) -> some View {
    if model.isLoading {
      skeletonGrid(width: width)
    } else if model.serials.isEmpty {
      EmptyStateView(systemImage: "play.tv", title: "Nothing here yet".localized)
        .frame(minHeight: 320)
    } else {
      serialsGrid(width: width)
    }
  }
  
  @ViewBuilder
  var contentTypePicker: some View {
#if os(iOS)
    Menu {
      ForEach(WatchingContentType.available(for: model.tab)) { type in
        Button {
          model.select(contentType: type)
        } label: {
          if type == model.contentType {
            Label(type.title.localized, systemImage: "checkmark")
          } else {
            Text(type.title.localized)
          }
        }
      }
    } label: {
      HStack(spacing: 8) {
        Label(model.contentType.title.localized, systemImage: "line.3.horizontal.decrease")
        Image(systemName: "chevron.down")
          .font(.caption.weight(.semibold))
          .foregroundStyle(Color.PTV.subtitle)
      }
      .foregroundStyle(Color.PTV.text)
      .padding(.horizontal, 16)
      .frame(minHeight: 44)
      .background(Color.PTV.selectionBackground, in: Capsule())
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 20)
    .padding(.vertical, 8)
    .accessibilityLabel("Content type".localized)
    .accessibilityValue(model.contentType.title.localized)
#else
    FilterChipBar(
      items: WatchingContentType.available(for: model.tab).map {
        FilterChipItem(id: $0.rawValue, title: $0.title.localized)
      },
      selection: Binding(
        get: { model.contentType.rawValue },
        set: {
          if let type = WatchingContentType(rawValue: $0) {
            model.select(contentType: type)
          }
        }
      ))
#endif
  }
  
  private func serialsGrid(width: CGFloat) -> some View {
    LazyVGrid(columns: PosterGridLayout.columns(width: width, horizontalPadding: 20), spacing: 24) {
      ForEach(model.serials) { serial in
        NavigationLink(value: Route.content(serial.contentID)) {
          WatchingSerialView(entry: serial)
        }
        .buttonStyle(PlainButtonStyle())
        .contextMenu { serialActions(serial) }
      }
    }
    .padding(.horizontal, 20)
    .padding(.top, 8)
  }
  
  @ViewBuilder
  private func serialActions(_ serial: WatchingEntry) -> some View {
    if model.tab == .watchlist {
      Button(role: .destructive) {
        Task { await model.removeFromWatching(serial) }
      } label: {
        Label("Remove from Watching", systemImage: "rectangle.stack.badge.minus")
      }
    }

    // Series require a concrete season/episode, which this summary payload does not provide.
    // Movie watchlist entries can safely use the item-level watched endpoint.
    if serial.kind == .movie {
      Button {
        Task { await model.setWatched(serial, value: true) }
      } label: {
        Label("Mark as Watched", systemImage: "checkmark.circle")
      }
    }

    if !libraryState.bookmarkFolders.isEmpty {
      Divider()
      ForEach(libraryState.bookmarkFolders) { folder in
        if let folderID = BookmarkFolderID(provider: serial.contentID.provider, integerValue: folder.id) {
          let selected = libraryState.isBookmarked(itemId: serial.contentID, folderId: folderID)
          Button {
            Task {
              try? await libraryState.setBookmark(itemId: serial.contentID, folderId: folderID, isOn: !selected)
            }
          } label: {
            Label(folder.title, systemImage: selected ? "checkmark" : "folder")
          }
        }
      }
    }
  }

  private func skeletonGrid(width: CGFloat) -> some View {
    LazyVGrid(columns: PosterGridLayout.columns(width: width, horizontalPadding: 20), spacing: 24) {
      ForEach(0..<12, id: \.self) { _ in
        PosterCard.placeholder(width: nil)
      }
    }
    .padding(.horizontal, 20)
    .padding(.top, 8)
  }
}

struct WatchingSerialView: View {
  var entry: WatchingEntry
  
  var body: some View {
    VStack(alignment: .center) {
      ZStack(alignment: .topTrailing) {
        image
        if let new = entry.newCount, new > 0 {
          newBadge(count: new)
        }
      }
      VStack(alignment: .center) {
        Text(entry.localizedTitle)
          .lineLimit(1)
          .font(.system(size: 16.0, weight: .medium))
          .foregroundStyle(Color.PTV.text)
        Text(entry.originalTitle)
          .lineLimit(1)
          .font(.system(size: 14.0, weight: .medium))
          .foregroundStyle(Color.PTV.subtitle)
      }
      .padding(.horizontal, 8)
    }
    .background(Color.clear)
  }
  
  var image: some View {
    // Match the common grid card (ContentItemView): 2:3 poster filling the column width.
    Color.PTV.skeleton
      .aspectRatio(2.0 / 3.0, contentMode: .fit)
      .frame(maxWidth: .infinity)
      .overlay {
        CachedAsyncImage(url: entry.posterURL) { image in
          image
            .resizable()
            .renderingMode(.original)
            .aspectRatio(contentMode: .fill)
        } placeholder: {
          Color.PTV.skeleton
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
  }
  
  func newBadge(count: Int) -> some View {
    Text("+\(count)")
      .font(.system(size: 13.0, weight: .bold))
      .foregroundStyle(Color.white)
      .padding(.horizontal, 7)
      .padding(.vertical, 3)
      .background(Color.accentColor)
      .clipShape(Capsule())
      .padding(6)
  }
}

struct WatchingView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return WatchingView(model: dependencies.featureFactories.browse.makeWatchingModel(tab: .newEpisodes))
      .appPreviewEnvironment(dependencies)
  }
}
