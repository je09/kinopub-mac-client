import AppKit
import SwiftUI
import KinoPubUI

struct HeroTrackpadSwipeCapture: NSViewRepresentable {
  let onSwipe: (Int) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(onSwipe: onSwipe) }

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    context.coordinator.install(for: view)
    return view
  }

  func updateNSView(_ view: NSView, context: Context) {
    context.coordinator.onSwipe = onSwipe
  }

  static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
    coordinator.removeMonitor()
  }

  @MainActor
  final class Coordinator {
    var onSwipe: (Int) -> Void
    private weak var view: NSView?
    private var monitor: Any?
    private var accumulatedX: CGFloat = 0
    private var didTrigger = false

    init(onSwipe: @escaping (Int) -> Void) {
      self.onSwipe = onSwipe
    }

    func install(for view: NSView) {
      self.view = view
      monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
        self?.handle(event)
        return event
      }
    }

    func removeMonitor() {
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
    }

    private func handle(_ event: NSEvent) {
      guard let view, view.window != nil,
            view.convert(view.bounds, to: nil).contains(event.locationInWindow)
      else { return }

      if event.phase == .began || event.momentumPhase == .began {
        accumulatedX = 0
        didTrigger = false
      }
      guard !didTrigger,
            abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) * 1.25
      else { return }

      accumulatedX += event.scrollingDeltaX
      guard abs(accumulatedX) >= 52 else { return }
      didTrigger = true
      onSwipe(accumulatedX > 0 ? 1 : -1)
    }
  }
}

struct HomeBrowseSections: View {
  @StateObject private var searchModel: SearchModel
  @StateObject private var collectionsModel: CollectionsModel
  @EnvironmentObject private var libraryState: LibraryViewState

  init(
    searchModel: @autoclosure @escaping () -> SearchModel,
    collectionsModel: @autoclosure @escaping () -> CollectionsModel
  ) {
    _searchModel = StateObject(wrappedValue: searchModel())
    _collectionsModel = StateObject(wrappedValue: collectionsModel())
  }

  var body: some View {
    Group {
      libraryShelf
      genreShelf
      collectionShelf
    }
    .task {
      await searchModel.loadGenres(previewLimit: AppleTVBrowseArtwork.browseGenreIDs.count)
      await libraryState.loadBookmarkFoldersIfNeeded()
    }
  }

  private var libraryShelf: some View {
    MediaShelf(title: "My Library".localized, showsChevron: false) {
      browseLink(.bookmarks, title: "Bookmarks".localized, icon: "square.grid.2x2", tint: .yellow)
      browseLink(.history, title: "History".localized, icon: "clock.arrow.circlepath", tint: .indigo)
      ForEach(libraryState.bookmarkFolders) { folder in
        if let libraryFolder = folder.libraryFolder {
          NavigationLink(value: Route.bookmarkFolder(libraryFolder)) {
            AppleTVBrowseCard(
              title: folder.title,
              systemImage: "folder.fill",
              tint: .orange)
          }
          .buttonStyle(.plain)
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("My Library".localized)
    .accessibilityIdentifier("home.library")
  }

  private var genreShelf: some View {
    MediaShelf(title: "Browse by Genre".localized, showsChevron: false) {
      ForEach(searchModel.browseGenres, id: \.id) { genre in
        GenreBrowseCard(
          genre: genre,
          imageURL: searchModel.genrePosters[genre.id],
          tint: AppleTVBrowseArtwork.tint(forGenreID: genre.id))
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Browse by Genre".localized)
    .accessibilityIdentifier("home.browse.genres")
  }

  @ViewBuilder
  private var collectionShelf: some View {
    if !collectionsModel.collections.isEmpty {
      MediaShelf(
        title: "Browse by Collection".localized,
        headerValue: Route.collections
      ) {
        ForEach(Array(collectionsModel.collections.prefix(8))) { collection in
          NavigationLink(value: Route.collection(collection)) {
            AppleTVBrowseCard(
              title: collection.title,
              imageURL: collectionsModel.collectionItems[collection.id]?.first?.posters.medium,
              tint: AppleTVBrowseArtwork.tint(forCollectionID: collection.id))
          }
          .buttonStyle(.plain)
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Browse by Collection".localized)
      .accessibilityIdentifier("home.browse.collections")
    }
  }

  private func browseLink(
    _ route: Route,
    title: String,
    icon: String,
    tint: Color,
    imageName: String? = nil
  ) -> some View {
    NavigationLink(value: route) {
      AppleTVBrowseCard(
        title: title,
        imageName: imageName,
        systemImage: icon,
        tint: tint)
    }
    .buttonStyle(.plain)
  }
}

