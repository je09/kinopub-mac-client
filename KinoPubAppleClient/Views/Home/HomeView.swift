//
//  HomeView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import AppKit
import SwiftUI
import KinoPubUI
import KinoPubBackend

struct HomeView: View {
  @EnvironmentObject var navigationState: NavigationState
  @EnvironmentObject var errorHandler: ErrorHandler
  @EnvironmentObject var authState: AuthState
  @StateObject private var model: HomeModel
  private let makeBrowseSearchModel: () -> SearchModel
  private let makeBrowseCollectionsModel: () -> CollectionsModel
  @EnvironmentObject private var visibility: SectionVisibilityStore
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.windowHeroScrollBinding) private var windowHeroScrollBinding
  @State private var featuredIndex = 0
  @State private var heroHovered = false
  @State private var trailerReadyItemID: Int?
  @State private var heroVideoMuted = true
  @State private var heroIsVisible = true
  @FocusState private var focusedHeroID: Int?
  
  init(
    model: @autoclosure @escaping () -> HomeModel,
    browseSearchModel: @autoclosure @escaping () -> SearchModel,
    browseCollectionsModel: @autoclosure @escaping () -> CollectionsModel
  ) {
    _model = StateObject(wrappedValue: model())
    makeBrowseSearchModel = browseSearchModel
    makeBrowseCollectionsModel = browseCollectionsModel
  }
  
  var body: some View {
    NavigationStack(path: $navigationState.homeRoutes) {
      ScrollView(.vertical) {
        LazyVStack(alignment: .leading, spacing: 0) {
          // Media itself is rendered once at the split-view/window level, from the left window edge
          // to the right. This layer supplies only hero gradients, controls and text.
          heroSection
          
          LazyVStack(alignment: .leading, spacing: 20) {
            ForEach(model.shelves) { shelf in
              if isShelfVisible(shelf) {
                shelfView(shelf)
              }
            }
            HomeBrowseSections(
              searchModel: makeBrowseSearchModel(),
              collectionsModel: makeBrowseCollectionsModel())
          }
          .padding(.top, 0)
          .padding(.bottom, 24)
          .background(Color.KinoPub.background)
        }
      }
      .windowHeroScrollTracking(updateHeroOffset)
      .coordinateSpace(name: "home-hero-scroll")
      // Geometry preferences are the macOS 14 fallback. On macOS 15+ scroll geometry supplies a
      // reliable offset even when this view is hosted inside NavigationSplitView's detail column.
      .onPreferenceChange(WindowHeroOffsetPreferenceKey.self) { minY in
        if #unavailable(macOS 15.0) { updateHeroOffset(minY) }
      }
      .background(Color.clear)
      .accessibilityIdentifier(AccessibilityID.homeScreen)
      .refreshable { await model.refresh() }
      // Include the trailer URL in the task identity: list items initially have no playable trailer
      // and are enriched asynchronously without changing their media id.
      .task(id: featuredPreviewTaskID) {
        trailerReadyItemID = nil
        guard let item = currentFeaturedItem,
              !reduceMotion,
              !(item.trailer?.url?.isEmpty ?? true)
        else { return }
        try? await Task.sleep(for: .seconds(3))
        guard !Task.isCancelled, currentFeaturedItem?.id == item.id else { return }
        trailerReadyItemID = item.id
      }
      .onChange(of: navigationState.sidebarSelection) { _ in
        if !homeIsCurrentScreen { muteHeroPreview() }
      }
      .onChange(of: navigationState.homeRoutes.isEmpty) { _ in
        if !homeIsCurrentScreen { muteHeroPreview() }
      }
      .onDisappear { muteHeroPreview() }
      // A zero-width verbatim title suppresses AppKit's fallback window title ("KinoPub") without
      // looking up the localization catalog's empty-string key.
      .navigationTitle(Text(verbatim: "\u{200B}"))
      // The native macOS toolbar owns the titlebar material.
      .heroScreenChrome()
      .toolbar {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) {
          ToolbarItem(placement: .primaryAction) {
            heroMuteToolbarContent
          }
          .sharedBackgroundVisibility(.hidden)
        } else {
          ToolbarItem(placement: .primaryAction) {
            heroMuteToolbarContent
          }
        }
#else
        ToolbarItem(placement: .primaryAction) {
          heroMuteToolbarContent
        }
#endif
      }
      .routeDestinations()
      .handleError(state: $errorHandler.state)
      .preference(key: WindowHeroMediaPreferenceKey.self, value: windowBackdropMedia)
    }
  }
  
  // Apple TV devotes roughly three quarters of its standard window to the feature stage.
  private var heroHeight: CGFloat { WindowHeroPolicy.homeHeight }

  private var usesNativeBackgroundExtension: Bool {
    HeroBackdropStyle.splitView.usesNativeBackgroundExtension
  }
  
  @ViewBuilder
  private var heroSection: some View {
    if model.featured.isEmpty {
      HeroBackdrop(
        imageURL: nil,
        height: heroHeight,
        transparentBase: true
      ) { EmptyView() }
        .accessibilityIdentifier(AccessibilityID.homeLoading)
    } else {
      GeometryReader { proxy in
        ZStack {
          if let hero = currentFeaturedItem {
            heroPage(hero)
              .id(hero.id)
              .frame(width: max(600, proxy.size.width))
              .transition(.opacity.combined(with: .scale(scale: 1.01)))
          }
          
          HStack {
            carouselArrow(offset: -1)
            Spacer()
            carouselArrow(offset: 1)
          }
          .padding(.horizontal, 6)
          
          VStack {
            Spacer()
            homeCarouselControls
              .padding(.bottom, 18)
          }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .legacyWindowHeroOffset(proxy.frame(in: .named("home-hero-scroll")).minY)
        .onHover { heroHovered = $0 }
        // Recognize carousel swipes alongside child controls instead of pre-empting their clicks.
        .simultaneousGesture(heroSwipeGesture)
        .overlay {
          HeroTrackpadSwipeCapture { offset in
            selectFeatured(offset: offset)
          }
          .allowsHitTesting(false)
        }
        .accessibilityAdjustableAction { direction in
          switch direction {
          case .increment: selectFeatured(offset: 1)
          case .decrement: selectFeatured(offset: -1)
          @unknown default: break
          }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: featuredIndex)
      }
      .frame(height: heroHeight)
      .onChange(of: model.featured.count) { count in
        if featuredIndex >= count { featuredIndex = 0 }
      }
    }
  }
  
  private func updateHeroOffset(_ minY: CGFloat) {
    let visible = WindowHeroPolicy.isVisible(minY: minY, height: heroHeight)
    if usesNativeBackgroundExtension {
      guard visible != heroIsVisible else { return }
      setHeroVisibility(visible)
      return
    }
    guard minY != windowHeroScrollBinding?.wrappedValue || visible != heroIsVisible else { return }
    Task { @MainActor in
      await Task.yield()
      windowHeroScrollBinding?.wrappedValue = minY
      setHeroVisibility(visible)
    }
  }

  private func setHeroVisibility(_ visible: Bool) {
    guard visible != heroIsVisible else { return }
    // The toolbar mute control uses this same visibility boundary. Start fading audio before the
    // state change removes that control, and keep the next hero appearance muted by default.
    if !visible { muteHeroPreview() }
    heroIsVisible = visible
  }

  private var homeIsCurrentScreen: Bool {
    navigationState.sidebarSelection == .new && navigationState.homeRoutes.isEmpty
  }

  private func muteHeroPreview() {
    if !heroVideoMuted { heroVideoMuted = true }
  }

  private var currentFeaturedItem: MediaItem? {
    guard model.featured.indices.contains(featuredIndex) else { return model.featured.first }
    return model.featured[featuredIndex]
  }
  
  private var featuredPreviewTaskID: String {
    guard let item = currentFeaturedItem else { return "none" }
    return "\(item.id)|\(item.trailer?.url ?? "")"
  }
  
  /// Publish poster and trailer together so the window can preload video behind the poster. The
  /// poster remains fully visible for three seconds and until the trailer reports a renderable frame.
  private var windowBackdropMedia: WindowHeroMedia? {
    guard !usesNativeBackgroundExtension, heroIsVisible, let item = currentFeaturedItem else { return nil }
    let trailerURL = item.trailer?.url
    let trailer = (!reduceMotion && !(trailerURL?.isEmpty ?? true)) ? trailerURL : nil
    return WindowHeroMedia(
      posterURL: item.posters.wide ?? item.posters.big,
      videoURL: trailer,
      revealVideo: trailerReadyItemID == item.id,
      videoMuted: heroVideoMuted,
      height: heroHeight,
      strongTextScrim: false)
  }
  
  @ViewBuilder
  private var heroMuteToolbarContent: some View {
    if homeIsCurrentScreen,
       heroIsVisible,
       currentFeaturedItem?.trailer?.url?.isEmpty == false {
      HeroMuteButton(isMuted: $heroVideoMuted)
    } else {
      emptyHeroToolbarSlot
    }
  }

  @ViewBuilder
  private var emptyHeroToolbarSlot: some View {
#if compiler(>=6.2)
    if #available(macOS 26.0, *) {
      // Keep the detail toolbar structurally present before trailer enrichment. Without an item,
      // macOS 26 initially places the floating sidebar below the traffic lights, then moves it when
      // the mute control appears. Suppress the placeholder's Liquid Glass background entirely.
      Color.clear
        .frame(width: 32, height: 32)
        .accessibilityHidden(true)
    } else {
      EmptyView()
    }
#else
    EmptyView()
#endif
  }

  private var homeCarouselControls: some View {
    HStack(spacing: 7) {
      ForEach(model.featured.indices, id: \.self) { index in
        Button {
          selectFeatured(index: index)
        } label: {
          Circle()
            .fill(index == featuredIndex ? Color.white : Color.white.opacity(0.42))
            .frame(width: 7, height: 7)
            .frame(width: 20, height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Featured item \(index + 1) of \(model.featured.count)")
        .accessibilityAddTraits(index == featuredIndex ? .isSelected : [])
      }
    }
    .padding(6)
  }
  
  private func carouselArrow(offset: Int) -> some View {
    Button {
      selectFeatured(offset: offset)
    } label: {
      Image(systemName: offset < 0 ? "chevron.left" : "chevron.right")
        .font(.system(size: 25, weight: .semibold))
        .frame(width: 28, height: 52)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(offset < 0 ? "Previous featured item" : "Next featured item")
    .foregroundStyle(.white.opacity(0.82))
    .opacity(model.featured.count > 1 ? (heroHovered ? 1 : 0.65) : 0)
    .allowsHitTesting(model.featured.count > 1)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: heroHovered)
  }
  
  private var heroSwipeGesture: some Gesture {
    DragGesture(minimumDistance: HeroCarouselSwipe.minimumDistance)
      .onEnded { value in
        guard model.featured.count > 1,
              let offset = HeroCarouselSwipe.offset(
                translation: value.translation,
                predictedEndTranslation: value.predictedEndTranslation)
        else { return }
        selectFeatured(offset: offset)
      }
  }

  private func selectFeatured(offset: Int) {
    guard !model.featured.isEmpty else { return }
    selectFeatured(index: (featuredIndex + offset + model.featured.count) % model.featured.count)
  }
  
  private func selectFeatured(index: Int) {
    guard model.featured.indices.contains(index) else { return }
    focusedHeroID = nil
    heroVideoMuted = true
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.8)) { featuredIndex = index }
  }
  
  @ViewBuilder
  private func heroPage(_ hero: MediaItem) -> some View {
    HeroBackdrop(
      imageURL: hero.posters.wide ?? hero.posters.big,
      videoURL: hero.trailer?.url,
      height: heroHeight,
      style: .splitView,
      videoMuted: $heroVideoMuted,
      showsCarouselControls: false
    ) {
      VStack(alignment: .leading, spacing: 8) {
        Text(hero.localizedTitle)
          .font(.system(size: 34, weight: .bold))
          .foregroundStyle(.white)
          .lineLimit(2)
        
        HStack(spacing: 5) {
          Image(systemName: "play.tv.fill")
          Text(([
            hero.isSeries ? "TV Show".localized : "Movie".localized
          ] + hero.genres.prefix(2).compactMap(\.title)).joined(separator: " · "))
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(.white.opacity(0.9))
        .lineLimit(1)
        
        if !hero.plot.isEmpty {
          Text(hero.plot)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white.opacity(0.72))
            .lineLimit(2)
            .frame(maxWidth: AppleTVLayout.heroMetadataWidth, alignment: .leading)
        }
        
        HStack(spacing: 12) {
          NavigationLink(value: Route.details(hero)) {
            Label("More Info".localized, systemImage: "info.circle")
              .font(.system(size: 16, weight: .semibold))
              .foregroundStyle(.black)
              .frame(minWidth: 154, minHeight: AppleTVLayout.heroButtonHeight)
              .background(Color.white, in: Capsule())
          }
          .buttonStyle(.plain)
          .focused($focusedHeroID, equals: hero.id)

          HeroBookmarkButton(item: hero)
        }
        .padding(.top, 4)
      }
      .frame(maxWidth: AppleTVLayout.heroContentWidth, alignment: .leading)
      .padding(.bottom, 28)
    }
    .contentShape(Rectangle())
    .onTapGesture { focusedHeroID = nil }
  }
  
  /// A shelf maps to a library category (via its filter's content type). Hide it from Home when the
  /// user has hidden that section in Profile → Sections. Skeleton/filterless shelves always show.
  private func isShelfVisible(_ shelf: HomeModel.Shelf) -> Bool {
    guard let type = shelf.filter?.contentType else { return true }
    return visibility.isVisible(.category(type))
  }
  
  @ViewBuilder
  private func shelfView(_ shelf: HomeModel.Shelf) -> some View {
    MediaShelf(
      title: shelf.title,
      onHeaderTap: shelf.filter.map { filter in
        { navigationState.homeRoutes.append(.filteredCatalog(filter, shelf.title)) }
      }
    ) {
      ForEach(Array(shelf.items.enumerated()), id: \.element.id) { index, item in
        NavigationLink(value: Route.details(item)) {
          // Apple TV's Home shelves let artwork carry the row; titles and ratings belong on detail
          // screens. Popular rows add the oversized chart number directly over the poster.
          PosterCard(
            imageURL: item.posters.medium,
            rank: shelf.ranked ? index + 1 : nil,
            width: AppleTVLayout.posterWidth
          )
          .overlay(alignment: .topTrailing) { MediaCardStatusBadge(item: item) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.localizedTitle)
      }
    }
  }
}

private struct HeroTrackpadSwipeCapture: NSViewRepresentable {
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

enum HeroCarouselSwipe {
  static let minimumDistance: CGFloat = 20
  private static let switchThreshold: CGFloat = 52
  private static let horizontalDominance: CGFloat = 1.25

  static func offset(
    translation: CGSize,
    predictedEndTranslation: CGSize
  ) -> Int? {
    guard abs(translation.width) > abs(translation.height) * horizontalDominance else { return nil }
    let horizontal = abs(predictedEndTranslation.width) > abs(translation.width)
      ? predictedEndTranslation.width
      : translation.width
    guard abs(horizontal) >= switchThreshold else { return nil }
    return horizontal < 0 ? 1 : -1
  }
}

private struct HomeBrowseSections: View {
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
        NavigationLink(value: Route.bookmarkFolder(folder)) {
          AppleTVBrowseCard(
            title: folder.title,
            systemImage: "folder.fill",
            tint: .orange)
        }
        .buttonStyle(.plain)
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

private struct HeroBookmarkButton: View {
  @EnvironmentObject private var libraryState: LibraryViewState
  @EnvironmentObject private var errorHandler: ErrorHandler
  let item: MediaItem

  var body: some View {
    Button {
      guard let folder = libraryState.bookmarkFolders.first else { return }
      toggle(folder)
    } label: {
      Image(systemName: libraryState.isInAnyBookmarkFolder(itemId: item.id) ? "checkmark" : "plus")
        .font(.system(size: 17, weight: .medium))
        .foregroundStyle(.white)
        .frame(
          width: AppleTVLayout.heroButtonHeight,
          height: AppleTVLayout.heroButtonHeight)
        .contentShape(Circle())
        .background(.white.opacity(0.22), in: Circle())
    }
    .buttonStyle(.plain)
    .disabled(libraryState.bookmarkFolders.isEmpty)
    .contextMenu {
      ForEach(libraryState.bookmarkFolders) { folder in
        let selected = libraryState.isBookmarked(itemId: item.id, folderId: folder.id)
        Button {
          toggle(folder)
        } label: {
          Label(folder.title, systemImage: selected ? "checkmark" : "folder")
        }
      }
    }
    .accessibilityLabel("Add to bookmarks".localized)
  }

  private func toggle(_ folder: Bookmark) {
    Task {
      do {
        _ = try await libraryState.toggleBookmark(itemId: item.id, folderId: folder.id)
      } catch {
        errorHandler.setError(error)
      }
    }
  }
}

struct HomeView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return HomeView(
      model: dependencies.featureFactories.browse.makeHomeModel(),
      browseSearchModel: dependencies.featureFactories.browse.makeSearchModel(),
      browseCollectionsModel: dependencies.featureFactories.browse.makeCollectionsModel(previewLimit: 8))
      .appPreviewEnvironment(dependencies)
  }
}
