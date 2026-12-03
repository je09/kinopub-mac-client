//
//  MediaItemView.swift
//  PTV
//
//  Composition only: owns screen state, sheets and the section stack. Section rendering lives in
//  `Sections/`; behavior lives in `MediaItemModel` and its loaders.
//

import Foundation
import SwiftUI
import PTVDomain
import PTVUI
import PTVKit
#if os(iOS)
import UIKit
#endif

struct MediaItemView: View {
  
  @EnvironmentObject var errorHandler: ErrorHandler
  @EnvironmentObject private var navigationState: NavigationState
  @Environment(\.featureFactories) private var injectedFeatures
  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.windowHeroScrollBinding) private var windowHeroScrollBinding
#if os(iOS)
  @Environment(\.dismiss) private var dismiss
#endif
  @StateObject private var itemModel: MediaItemModel
  
  @State private var plotExpanded: Bool = false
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
  
  private var isSkeleton: Bool { !itemModel.itemLoaded }

  /// Deep-links a filtered catalog into the sidebar Library category (shared by facet sections).
  private var openCategorySection: (MediaQuery) -> Void {
    { filter in
      navigationState.pendingCategoryFilter = filter
      navigationState.sidebarSelection = .category(KinoPubFilterMapping.mediaType(from: filter.kind))
    }
  }
  
  /// The macOS sidebar lets facets deep-link into a catalog section.
  private var usesSidebarSections: Bool {
#if os(iOS)
    false
#else
    true
#endif
  }
  
  private var heroHeight: CGFloat {
#if os(iOS)
    dynamicTypeSize.isAccessibilitySize ? 720 : 558
#else
    558
#endif
  }

  private var usesNativeBackgroundExtension: Bool {
    HeroBackdropStyle.splitView.usesNativeBackgroundExtension
  }

  private var windowBackdropMedia: WindowHeroMedia? {
    guard !usesNativeBackgroundExtension, heroIsVisible else { return nil }
    let hero = itemModel.heroDisplay
    let trailer = (!reduceMotion && hero.trailerURL != nil) ? hero.trailerURL : nil
    guard !hero.posterURL.isEmpty || trailer != nil else { return nil }
    return WindowHeroMedia(
      posterURL: hero.posterURL,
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
          Color.PTV.background
        }
      }
    }
    .windowHeroScrollTracking(updateHeroOffset)
    .coordinateSpace(name: "media-hero-scroll")
    .onPreferenceChange(WindowHeroOffsetPreferenceKey.self) { minY in
      if #unavailable(macOS 15.0) { updateHeroOffset(minY) }
    }
    .background(Color.clear)
#if os(iOS)
    .toolbar(.hidden, for: .tabBar)
    .onDisappear { MobileTabBarVisibility.show() }
    .overlay(alignment: .topLeading) {
      Button {
        MobileTabBarVisibility.show()
        dismiss()
      } label: {
        Image(systemName: "chevron.left")
          .font(.system(size: 18, weight: .semibold))
          .frame(width: 44, height: 44)
          .background(.ultraThinMaterial, in: Circle())
      }
      .buttonStyle(.plain)
      .foregroundStyle(.white)
      .padding(.leading, 16)
      .padding(.top, 48)
      .accessibilityLabel("Back".localized)
    }
#endif
    .accessibilityIdentifier(AccessibilityID.detailScreen)
    .preference(key: WindowHeroMediaPreferenceKey.self, value: windowBackdropMedia)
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
        if heroIsVisible, itemModel.heroDisplay.trailerURL != nil {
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

#if os(iOS)
@MainActor
private enum MobileTabBarVisibility {
  static func show() {
    guard let scene = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene })
      .first(where: { $0.activationState == .foregroundActive }),
      let root = scene.keyWindow?.rootViewController,
      let tabController = findTabController(in: root)
    else { return }

    tabController.tabBar.isHidden = false
    tabController.tabBar.alpha = 1
  }

  private static func findTabController(in controller: UIViewController) -> UITabBarController? {
    if let tabController = controller as? UITabBarController { return tabController }
    if let presented = controller.presentedViewController,
       let found = findTabController(in: presented) { return found }
    for child in controller.children {
      if let found = findTabController(in: child) { return found }
    }
    return nil
  }
}
#endif

struct MediaItemView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return NavigationStack {
      MediaItemView(
        model: dependencies.featureFactories.media.makeMediaItemModel(
          id: 1))
    }
    .appPreviewEnvironment(dependencies)
  }
}
