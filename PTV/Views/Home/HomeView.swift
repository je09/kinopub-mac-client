//
//  HomeView.swift
//  PTV
//

import SwiftUI
import PTVDomain
import PTVUI
#if os(iOS)
import UIKit
#endif

struct HomeView: View {
  @EnvironmentObject var navigationState: NavigationState
  @EnvironmentObject var errorHandler: ErrorHandler
  @EnvironmentObject var authState: AuthState
  @EnvironmentObject private var account: AccountProfileState
  @StateObject private var model: HomeModel
  private let makeBrowseSearchModel: () -> SearchModel
  private let makeBrowseCollectionsModel: () -> CollectionsModel
  @EnvironmentObject private var visibility: SectionVisibilityStore
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.windowHeroScrollBinding) private var windowHeroScrollBinding
#if os(iOS)
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
  @State private var featuredIndex = 0
  @State private var heroHovered = false
  @State private var trailerReadyItemID: ContentID?
  @State private var heroVideoMuted = true
  @State private var heroIsVisible = true
  @FocusState private var focusedHeroID: ContentID?
  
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
          .background(homeShelfBackground)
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
              item.trailerURL != nil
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
      // A zero-width verbatim title suppresses AppKit's fallback window title ("pTV") without
      // looking up the localization catalog's empty-string key.
      .navigationTitle(Text(verbatim: "\u{200B}"))
      // The native macOS toolbar owns the titlebar material.
      .heroScreenChrome()
      .toolbar {
#if compiler(>=6.2)
        if #available(macOS 26.0, iOS 26.0, *) {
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
  private var heroHeight: CGFloat {
#if os(iOS)
    horizontalSizeClass == .compact
      ? min(540, max(460, UIScreen.main.bounds.height * 0.62))
      : WindowHeroPolicy.homeHeight
#else
    WindowHeroPolicy.homeHeight
#endif
  }

  private var homeShelfBackground: Color {
#if os(iOS)
    .black
#else
    Color.PTV.background
#endif
  }

  private var usesNativeBackgroundExtension: Bool {
    HeroBackdropStyle.splitView.usesNativeBackgroundExtension
  }
  
  @ViewBuilder
  private var heroSection: some View {
    if model.featured.isEmpty {
#if os(iOS)
      ZStack {
        Color.clear
        ProgressView()
          .controlSize(.large)
      }
      .frame(maxWidth: .infinity)
      .frame(height: heroHeight)
      .accessibilityIdentifier(AccessibilityID.homeLoading)
#else
      HeroBackdrop(
        imageURL: nil,
        height: heroHeight,
        transparentBase: true
      ) { EmptyView() }
      .accessibilityIdentifier(AccessibilityID.homeLoading)
#endif
    } else {
      GeometryReader { proxy in
        ZStack {
          if let hero = currentFeaturedItem {
            heroPage(hero)
              .id(hero.id)
              .frame(width: heroPageWidth(available: proxy.size.width))
              .transition(.opacity.combined(with: .scale(scale: 1.01)))
          }
          
#if os(iOS)
          if horizontalSizeClass != .compact {
            carouselArrows
          }
#else
          carouselArrows
#endif

#if os(iOS)
          if horizontalSizeClass == .compact {
            mobileHomeHeader
              .frame(maxHeight: .infinity, alignment: .top)
          }
#endif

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
  
  private func heroPageWidth(available: CGFloat) -> CGFloat {
#if os(iOS)
    available
#else
    max(600, available)
#endif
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

  private var currentFeaturedItem: HomeHeroItem? {
    guard model.featured.indices.contains(featuredIndex) else { return model.featured.first }
    return model.featured[featuredIndex]
  }
  
  private var featuredPreviewTaskID: String {
    guard let item = currentFeaturedItem else { return "none" }
    return "\(item.id.rawValue)|\(item.trailerURL?.absoluteString ?? "")"
  }
  
  /// Publish poster and trailer together so the window can preload video behind the poster. The
  /// poster remains fully visible for three seconds and until the trailer reports a renderable frame.
  private var windowBackdropMedia: WindowHeroMedia? {
    guard !usesNativeBackgroundExtension, heroIsVisible, let item = currentFeaturedItem else { return nil }
    let trailer = (!reduceMotion && item.trailerURL != nil) ? item.trailerURL?.absoluteString : nil
    return WindowHeroMedia(
      posterURL: item.posterURL?.absoluteString ?? "",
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
       currentFeaturedItem?.trailerURL != nil {
      HeroMuteButton(isMuted: $heroVideoMuted)
    }
  }

  private var carouselArrows: some View {
    HStack {
      carouselArrow(offset: -1)
      Spacer()
      carouselArrow(offset: 1)
    }
    .padding(.horizontal, 6)
  }

  private var homeCarouselControls: some View {
    HStack(spacing: 7) {
      ForEach(model.featured.indices, id: \.self) { index in
        Button {
          selectFeatured(index: index)
        } label: {
#if os(iOS)
          Capsule()
            .fill(index == featuredIndex ? Color.white : Color.white.opacity(0.42))
            .frame(width: index == featuredIndex ? 20 : 7, height: 7)
            .frame(width: 24, height: 20)
            .contentShape(Rectangle())
#else
          Circle()
            .fill(index == featuredIndex ? Color.white : Color.white.opacity(0.42))
            .frame(width: 7, height: 7)
            .frame(width: 20, height: 20)
            .contentShape(Rectangle())
#endif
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
  private func heroPage(_ hero: HomeHeroItem) -> some View {
    HeroBackdrop(
      imageURL: hero.posterURL?.absoluteString ?? "",
      videoURL: hero.trailerURL?.absoluteString,
      height: heroHeight,
      style: .splitView,
      videoMuted: $heroVideoMuted,
      showsCarouselControls: false
    ) {
#if os(iOS)
      if horizontalSizeClass == .compact {
        compactHeroContent(hero)
      } else {
        regularHeroContent(hero)
      }
#else
      regularHeroContent(hero)
#endif
    }
    .contentShape(Rectangle())
    .onTapGesture { focusedHeroID = nil }
  }

  private func regularHeroContent(_ hero: HomeHeroItem) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      heroTitle(hero, alignment: .leading)
      heroMetadata(hero)
      heroPlot(hero, alignment: .leading)
      heroActions(hero)
        .padding(.top, 4)
    }
    .frame(maxWidth: AppleTVLayout.heroContentWidth, alignment: .leading)
    .padding(.bottom, heroContentBottomPadding)
  }

#if os(iOS)
  private func compactHeroContent(_ hero: HomeHeroItem) -> some View {
    VStack(spacing: 8) {
      heroTitle(hero, alignment: .center)
      heroMetadata(hero)
      heroPlot(hero, alignment: .center)
      heroActions(hero)
        .padding(.top, 4)
    }
    .frame(maxWidth: .infinity, alignment: .center)
    .multilineTextAlignment(.center)
    .padding(.horizontal, 8)
    .padding(.bottom, heroContentBottomPadding)
  }

  private var mobileHomeHeader: some View {
    HStack {
      Text("Home".localized)
        .font(.largeTitle.bold())
        .foregroundStyle(.white)
      Spacer()
      Button {
        navigationState.sidebarSelection = .profile
      } label: {
        CachedAsyncImage(url: account.avatarURL) { image in
          image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
          Image(systemName: "person.crop.circle.fill")
            .resizable()
            .symbolRenderingMode(.hierarchical)
        }
        .frame(width: 38, height: 38)
        .clipShape(Circle())
        .overlay { Circle().stroke(.white.opacity(0.35), lineWidth: 1) }
        .frame(width: 44, height: 44)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Profile".localized)
    }
    .padding(.horizontal, 20)
    .padding(.top, 48)
  }
#endif

  private func heroTitle(_ hero: HomeHeroItem, alignment: TextAlignment) -> some View {
    Text(hero.localizedTitle)
      .font(.system(size: 34, weight: .bold))
      .foregroundStyle(.white)
      .multilineTextAlignment(alignment)
      .lineLimit(2)
  }

  private func heroMetadata(_ hero: HomeHeroItem) -> some View {
    HStack(spacing: 5) {
      Image(systemName: "play.tv.fill")
      Text(([
        hero.kind.isSeries ? "TV Show".localized : "Movie".localized
      ] + hero.genres.prefix(2)).joined(separator: " · "))
    }
    .font(.system(size: 15, weight: .medium))
    .foregroundStyle(.white.opacity(0.9))
    .lineLimit(1)
  }

  @ViewBuilder
  private func heroPlot(_ hero: HomeHeroItem, alignment: Alignment) -> some View {
    if let plot = hero.plot, !plot.isEmpty {
      Text(plot)
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(.white.opacity(0.72))
        .lineLimit(2)
        .frame(maxWidth: AppleTVLayout.heroMetadataWidth, alignment: alignment)
    }
  }

  private func heroActions(_ hero: HomeHeroItem) -> some View {
    HStack(spacing: 12) {
      NavigationLink(value: Route.content(hero.contentID)) {
        Label("More Info".localized, systemImage: "info.circle")
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(.black)
          .frame(minWidth: 154, minHeight: AppleTVLayout.heroButtonHeight)
          .background(Color.white, in: Capsule())
      }
      .buttonStyle(.plain)
      .focused($focusedHeroID, equals: hero.id)

      HeroBookmarkButton(contentID: hero.contentID)
    }
    .contentShape(Rectangle())
    .onTapGesture { focusedHeroID = nil }
  }
  
  private var heroContentBottomPadding: CGFloat {
#if os(iOS)
    68
#else
    28
#endif
  }

  /// A shelf maps to a library category. Hide it from Home when the user has hidden that section
  /// in Profile → Sections. Skeleton/filterless shelves always show.
  private func isShelfVisible(_ shelf: HomeShelf) -> Bool {
    guard let category = shelf.category else { return true }
    let sidebarItem: SidebarItem = category == .serial ? .category(.serial) : .category(.movie)
    return visibility.isVisible(sidebarItem)
  }
  
  @ViewBuilder
  private func shelfView(_ shelf: HomeShelf) -> some View {
    MediaShelf(
      title: shelf.title,
      onHeaderTap: shelf.category.map { category in
        {
          let query = CatalogQuery(
            kind: category == .serial ? .serial : .movie)
          navigationState.homeRoutes.append(.filteredCatalogQuery(query, shelf.title))
        }
      }
    ) {
      ForEach(Array(shelf.items.enumerated()), id: \.element.id) { index, item in
        NavigationLink(value: Route.content(item.id)) {
          // Apple TV's Home shelves let artwork carry the row; titles and ratings belong on detail
          // screens. Popular rows add the oversized chart number directly over the poster.
          PosterCard(
            imageURL: item.posters.medium,
            rank: shelf.ranked ? index + 1 : nil,
            width: AppleTVLayout.posterWidth
          )
          .overlay(alignment: .topTrailing) { MediaCardStatusBadge(summary: item) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.localizedTitle)
      }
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

struct HeroBookmarkButton: View {
  @EnvironmentObject private var libraryState: LibraryViewState
  @EnvironmentObject private var errorHandler: ErrorHandler
  let contentID: ContentID

  var body: some View {
    Button {
      guard let folder = libraryState.bookmarkFolders.first,
            let folderID = BookmarkFolderID(provider: contentID.provider, integerValue: folder.id)
      else { return }
      toggle(folderID)
    } label: {
      Image(systemName: libraryState.isInAnyBookmarkFolder(itemId: contentID) ? "checkmark" : "plus")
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
        if let folderID = BookmarkFolderID(provider: contentID.provider, integerValue: folder.id) {
          let selected = libraryState.isBookmarked(itemId: contentID, folderId: folderID)
          Button {
            toggle(folderID)
          } label: {
            Label(folder.title, systemImage: selected ? "checkmark" : "folder")
          }
        }
      }
    }
    .accessibilityLabel("Add to bookmarks".localized)
  }

  private func toggle(_ folderID: BookmarkFolderID) {
    Task {
      do {
        _ = try await libraryState.toggleBookmark(itemId: contentID, folderId: folderID)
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
