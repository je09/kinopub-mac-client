//
//  MediaItemView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 28.07.2023.
//
//  Composition only: owns screen state, sheets and the section stack. Section rendering lives in
//  `Sections/`; behavior lives in `MediaItemModel` and its loaders.
//

import Foundation
import SwiftUI
import KinoPubUI
import KinoPubBackend
import KinoPubKit

struct MediaItemView: View {
  
  @EnvironmentObject var errorHandler: ErrorHandler
  @EnvironmentObject private var navigationState: NavigationState
  @Environment(\.featureFactories) private var injectedFeatures
  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.windowHeroScrollBinding) private var windowHeroScrollBinding
  @StateObject private var itemModel: MediaItemModel
  
  @State private var plotExpanded: Bool = false
  @State private var showComments: Bool = false
  @State private var showCastCrew: Bool = false
  @State private var showFacts: Bool = false
  @State private var showReviews: Bool = false
  /// Non-nil when the full-screen stills viewer is open, holding the index being shown.
  @State private var stillSelection: StillSelection?
  @State private var showCreateFolder: Bool = false
  @State private var newFolderName: String = ""
  /// Person picked in the Cast & Crew modal — pushed onto this page's stack after the modal closes.
  @State private var pendingPersonRoute: Route?
  @State private var showPerson: Bool = false
  @State private var heroIsVisible = true
  @State private var heroVideoMuted = true
  
  init(model: @autoclosure @escaping () -> MediaItemModel) {
    _itemModel = StateObject(wrappedValue: model())
  }
  
  private var mediaItem: MediaItem { itemModel.mediaItem }
  private var isSkeleton: Bool { !itemModel.itemLoaded }

  /// Deep-links a filtered catalog into the sidebar Library category (shared by facet sections).
  private var openCategorySection: (MediaItemsFilter) -> Void {
    { filter in
      navigationState.pendingCategoryFilter = filter
      navigationState.sidebarSelection = .category(filter.contentType)
    }
  }
  
  /// The macOS sidebar lets facets deep-link into a catalog section.
  private var usesSidebarSections: Bool {
    return true
  }
  
  private let heroHeight: CGFloat = 558

  private var usesNativeBackgroundExtension: Bool {
    HeroBackdropStyle.splitView.usesNativeBackgroundExtension
  }

  private var windowBackdropMedia: WindowHeroMedia? {
    guard !usesNativeBackgroundExtension, heroIsVisible else { return nil }
    let poster = mediaItem.posters.wide ?? mediaItem.posters.big
    let trailerURL = mediaItem.trailer?.url
    let trailer = (!reduceMotion && !(trailerURL?.isEmpty ?? true)) ? trailerURL : nil
    guard !poster.isEmpty || trailer != nil else { return nil }
    return WindowHeroMedia(
      posterURL: poster,
      videoURL: trailer,
      revealVideo: trailer != nil,
      videoMuted: heroVideoMuted,
      height: heroHeight,
      strongTextScrim: true)
  }

  var body: some View {
    ScrollView(.vertical) {
      VStack(alignment: .leading, spacing: 16) {
        hero
        detailSections
      }
      .padding(.bottom, 32)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(alignment: .top) {
        VStack(spacing: 0) {
          Color.clear.frame(height: heroHeight)
          Color.KinoPub.background
        }
      }
    }
    .windowHeroScrollTracking(updateHeroOffset)
    .coordinateSpace(name: "media-hero-scroll")
    .onPreferenceChange(WindowHeroOffsetPreferenceKey.self) { minY in
      if #unavailable(macOS 15.0) { updateHeroOffset(minY) }
    }
    .background(Color.clear)
    .accessibilityIdentifier(AccessibilityID.detailScreen)
    .preference(key: WindowHeroMediaPreferenceKey.self, value: windowBackdropMedia)
    .sheet(isPresented: $showComments) {
      CommentsView(
        store: features.media.makeCommentsStore(mediaID: mediaItem.id)
      )
    }
    .sheet(
      isPresented: $showCastCrew,
      onDismiss: {
        // The modal closed; if a person was picked, open their section on this page.
        if pendingPersonRoute != nil { showPerson = true }
      }
    ) {
      CastCrewView(
        directors: itemModel.directorNames,
        actors: itemModel.castNames,
        staff: itemModel.extras.staff,
        onSelect: { name, field in
          pendingPersonRoute = .personSearch(name, field, name)
        })
    }
    // Programmatic push onto whichever navigation stack hosts this page.
    .navigationDestination(isPresented: $showPerson) {
      if let route = pendingPersonRoute {
        RouteDestinationView(route: route)
      }
    }
    .onChange(of: showPerson) { presented in
      if !presented { pendingPersonRoute = nil }
    }
    .sheet(isPresented: $showFacts) {
      FactsView(facts: itemModel.extras.facts)
    }
    .sheet(isPresented: $showReviews) {
      ReviewsView(reviews: itemModel.extras.reviews)
    }
    .sheet(item: $stillSelection) { selection in
      StillsViewer(images: itemModel.extras.images, startIndex: selection.index)
    }
    .alert("New folder".localized, isPresented: $showCreateFolder) {
      TextField("Folder name".localized, text: $newFolderName)
      Button("Cancel".localized, role: .cancel) {}
      Button("Create".localized) { itemModel.createFolderAndAdd(named: newFolderName) }
    }
    .toast(message: $itemModel.toastMessage)
    // The native macOS toolbar owns the titlebar material and scroll-edge transition.
    .heroScreenChrome()
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        if heroIsVisible, mediaItem.trailer?.url?.isEmpty == false {
          HeroMuteButton(isMuted: $heroVideoMuted)
        }
      }
    }
    .task {
      itemModel.fetchData()
      itemModel.loadBookmarkFolders()
    }
    // Returning from the player: re-read local progress for instant feedback and refetch the
    // server so the resume button and episode progress bars reflect what was just watched.
    .onAppear {
      itemModel.refreshOnReappear()
    }
    .onChange(of: navigationState.sidebarSelection) { _ in
      muteHeroPreview()
    }
    .onDisappear { muteHeroPreview() }
    // Cache artwork/title locally so a started title can resume in Continue Watching.
    .onChange(of: itemModel.itemLoaded) { loaded in
      if loaded {
        itemModel.cacheLoadedItem()
      }
    }
    .handleError(state: $errorHandler.state)
  }

  @ViewBuilder
  private var hero: some View {
    MediaHeroSection(
      model: itemModel,
      plotExpanded: $plotExpanded,
      showCastCrew: $showCastCrew,
      showCreateFolder: $showCreateFolder,
      newFolderName: $newFolderName,
      usesSidebar: usesSidebarSections,
      videoMuted: $heroVideoMuted)
      .background {
        GeometryReader { proxy in
          Color.clear.legacyWindowHeroOffset(
            proxy.frame(in: .named("media-hero-scroll")).minY)
        }
      }
  }

  @ViewBuilder
  private var detailSections: some View {
    MediaEpisodesSection(model: itemModel)
    MediaTrailersSection(model: itemModel)
    MediaStillsSection(
      extras: itemModel.extras,
      itemLoaded: itemModel.itemLoaded,
      stillSelection: $stillSelection)
    MediaDescriptionSection(
      display: itemModel.mediaDescriptionDisplay(
        usesSidebar: usesSidebarSections,
        openSection: openCategorySection))
    MediaFactsSection(
      extras: itemModel.extras,
      itemLoaded: itemModel.itemLoaded,
      showFacts: $showFacts)
    MediaReviewsSection(
      extras: itemModel.extras,
      itemLoaded: itemModel.itemLoaded,
      showReviews: $showReviews)
    MediaRelatedSection(model: itemModel)
    MediaPeopleShelvesSection(model: itemModel)
    MediaMetadataSection(
      display: itemModel.metadataDisplay(
        usesSidebar: usesSidebarSections,
        openSection: openCategorySection))
    MediaCommentsSection(showComments: $showComments, isSkeleton: isSkeleton)
  }

  private var updateHeroOffset: (CGFloat) -> Void {
    { minY in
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
  }

  private func setHeroVisibility(_ visible: Bool) {
    guard visible != heroIsVisible else { return }
    if !visible { muteHeroPreview() }
    heroIsVisible = visible
  }

  private func muteHeroPreview() {
    if !heroVideoMuted { heroVideoMuted = true }
  }
}

struct MediaItemView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return NavigationStack {
      MediaItemView(
        model: dependencies.featureFactories.media.makeMediaItemModel(
          id: MediaItem.mock().id))
    }
    .appPreviewEnvironment(dependencies)
  }
}
