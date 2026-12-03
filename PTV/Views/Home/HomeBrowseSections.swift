import SwiftUI
#if canImport(AppKit)
import AppKit
#endif
import PTVUI


struct HeroTrackpadSwipeRecognizer {
  static let threshold: CGFloat = 90
  static let horizontalDominance: CGFloat = 1.5
  static let cooldown: TimeInterval = 0.4
  static let idleReset: TimeInterval = 0.25

  struct Event {
    var deltaX: CGFloat
    var deltaY: CGFloat
    var isBegan: Bool = false
    var isEnded: Bool = false
    var isMomentum: Bool = false
    var timestamp: TimeInterval
  }

  private var accumulatedX: CGFloat = 0
  private var accumulatedY: CGFloat = 0
  private var didStep = false
  private var lastEventTime: TimeInterval = -.greatestFiniteMagnitude
  private var lastStepTime: TimeInterval = -.greatestFiniteMagnitude

  mutating func step(for event: Event) -> Int? {
    if event.isMomentum {
      didStep = true
      accumulatedX = 0
      accumulatedY = 0
      lastEventTime = event.timestamp
      return nil
    }

    if event.isBegan || event.timestamp - lastEventTime > Self.idleReset { resetGesture() }
    lastEventTime = event.timestamp

    if event.isEnded {
      resetGesture()
      return nil
    }

    guard !didStep else { return nil }

    accumulatedX += event.deltaX
    accumulatedY += event.deltaY

    guard abs(accumulatedX) >= Self.threshold,
          abs(accumulatedX) > abs(accumulatedY) * Self.horizontalDominance
    else { return nil }

    didStep = true
    guard event.timestamp - lastStepTime >= Self.cooldown else { return nil }
    lastStepTime = event.timestamp
    return accumulatedX < 0 ? 1 : -1
  }

  private mutating func resetGesture() {
    accumulatedX = 0
    accumulatedY = 0
    didStep = false
  }
}

#if os(macOS)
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
    private var recognizer = HeroTrackpadSwipeRecognizer()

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
      // The monitor is app-wide, so restrict it to scrolls landing on this hero in its own window.
      guard let view, let window = view.window, event.window === window,
            view.convert(view.bounds, to: nil).contains(event.locationInWindow)
      else { return }

      let recognized = HeroTrackpadSwipeRecognizer.Event(
        deltaX: event.scrollingDeltaX,
        deltaY: event.scrollingDeltaY,
        isBegan: event.phase.contains(.began),
        isEnded: event.phase.contains(.ended) || event.phase.contains(.cancelled),
        isMomentum: !event.momentumPhase.isEmpty,
        timestamp: event.timestamp)

      guard let offset = recognizer.step(for: recognized) else { return }
      onSwipe(offset)
    }
  }
}
#else
struct HeroTrackpadSwipeCapture: View {
  let onSwipe: (Int) -> Void

  var body: some View {
    Color.clear
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: HeroTrackpadSwipeRecognizer.threshold)
          .onEnded { value in
            guard abs(value.translation.width) > abs(value.translation.height) else { return }
            onSwipe(value.translation.width < 0 ? 1 : -1)
          })
  }
}
#endif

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
