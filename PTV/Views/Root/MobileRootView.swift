import SwiftUI
import KinoPubBackend
import PTVDomain
import PTVKit
import PTVUI

#if os(iOS)
struct MobileRootView: View {
  private enum Tab: String, Hashable {
    case search, watching, home, history, more
  }

  @Environment(\.featureFactories) private var injectedFeatures
  @Environment(\.appNotificationCenter) private var notificationCenter
  @Environment(\.openPlayer) private var openPlayer
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @EnvironmentObject private var navigationState: NavigationState
  @EnvironmentObject private var authState: AuthState
  @EnvironmentObject private var networkMonitor: NetworkMonitor
  @EnvironmentObject private var sectionVisibility: SectionVisibilityStore
  @State private var selectedTab: Tab = .home
  @State private var morePath: [SidebarItem] = []
  @State private var heroMedia: WindowHeroMedia?
  @State private var readyHeroVideoURL: String?
  @State private var presentedLayoutPlayer = false
  private let requestedLayoutSection: SidebarItem?

  init() {
    let environment = ProcessInfo.processInfo.environment
    let requestedTab = environment["PTV_LAYOUT_TAB"].flatMap(Tab.init(rawValue:))
    let requestedSection = Self.layoutSection(named: environment["PTV_LAYOUT_SECTION"])
    requestedLayoutSection = requestedSection
    _selectedTab = State(initialValue: requestedSection == nil ? requestedTab ?? .home : .more)
    _morePath = State(initialValue: [])
  }

  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }

  private static func layoutSection(named name: String?) -> SidebarItem? {
    switch name {
    case "movies": .category(.movie)
    case "series": .category(.serial)
    case "new-episodes": .newEpisodes
    case "bookmarks": .bookmarks
    case "downloads": .downloads
    case "collections": .collections
    case "sport": .sport
    case "profile": .profile
    default: nil
    }
  }

  var body: some View {
    if authState.shouldShowAuthentication {
      AuthView(model: features.auth.makeModel())
        .task { await checkAuthorization() }
    } else {
      tabs
        .background { heroBackground }
        .onPreferenceChange(WindowHeroMediaPreferenceKey.self, perform: updateHero)
        .onChange(of: selectedTab) { _ in clearHero() }
        .onChange(of: navigationState.sidebarSelection) { item in
          guard let item else { return }
          select(item)
        }
        .onReceive(notificationCenter.publisher(for: .openDownloads)) { _ in
          select(.downloads)
        }
        .task {
          await checkAuthorization()
          presentLayoutDetailIfRequested()
          presentLayoutPlayerIfRequested()
        }
    }
  }

  private var tabs: some View {
    TabView(selection: $selectedTab) {
      networkSection(.search)
        .tabItem { tabLabel("Search".localized, systemImage: "magnifyingglass") }
        .tag(Tab.search)

      networkSection(.watching)
        .tabItem { tabLabel("Watching".localized, systemImage: "play.tv") }
        .tag(Tab.watching)

      networkSection(.new)
        .tabItem { tabLabel("Home".localized, systemImage: "house") }
        .tag(Tab.home)

      networkSection(.history)
        .tabItem { tabLabel("History".localized, systemImage: "clock.arrow.circlepath") }
        .tag(Tab.history)

      more
        .tabItem { tabLabel("More".localized, systemImage: "ellipsis") }
        .tag(Tab.more)
    }
    .toolbarBackground(Color.PTV.background, for: .tabBar)
    .toolbarBackground(.visible, for: .tabBar)
    .toolbarColorScheme(.dark, for: .tabBar)
  }

  @ViewBuilder
  private func tabLabel(_ title: String, systemImage: String) -> some View {
    if dynamicTypeSize.isAccessibilitySize {
      Image(systemName: systemImage)
        .accessibilityLabel(title)
    } else {
      Label(title, systemImage: systemImage)
    }
  }

  @ViewBuilder
  private func networkSection(_ item: SidebarItem) -> some View {
    if networkMonitor.isOnline {
      SidebarNavigationDetail(selection: .constant(item))
    } else {
      VStack(spacing: 16) {
        Image(systemName: "wifi.slash")
          .font(.largeTitle)
        Text("Needs a connection".localized)
          .font(.title2.weight(.semibold))
        Text("This section isn't available offline.".localized)
          .foregroundStyle(Color.PTV.subtitle)
        Button("Go to Downloads".localized) { select(.downloads) }
          .buttonStyle(.borderedProminent)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color.PTV.background)
    }
  }

  private var more: some View {
    NavigationStack(path: $morePath) {
      List {
        Section("Library".localized) {
          ForEach(SidebarItem.libraryCategories, id: \.self) { type in
            if sectionVisibility.isVisible(.category(type)) {
              moreLink(.category(type))
            }
          }
          ForEach(CatalogPreset.visible) { preset in
            if sectionVisibility.isVisible(.preset(preset)) {
              moreLink(.preset(preset))
            }
          }
          if sectionVisibility.isVisible(.sport) { moreLink(.sport) }
          moreLink(.collections)
        }

        Section("Other".localized) {
          ForEach([SidebarItem.newEpisodes, .watching, .bookmarks, .downloads]) { item in
            if sectionVisibility.isVisible(item) { moreLink(item) }
          }
        }

        Section { moreLink(.profile) }
      }
      .listStyle(.insetGrouped)
      .scrollContentBackground(.hidden)
      .background(Color.PTV.background)
      .navigationTitle("More".localized)
      .navigationBarTitleDisplayMode(.inline)
      .toolbarBackground(Color.PTV.background, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
      .toolbarColorScheme(.dark, for: .navigationBar)
      .navigationDestination(for: SidebarItem.self) { item in
        SidebarNavigationDetail(selection: .constant(item))
          .environment(\.sectionEmbedded, true)
      }
    }
    .onChange(of: networkMonitor.isOnline) { online in
      if !online { morePath = [.downloads] }
    }
    .task {
      guard let requestedLayoutSection else { return }
      await Task.yield()
      morePath = [requestedLayoutSection]
    }
  }

  private func moreLink(_ item: SidebarItem) -> some View {
    let locked = !networkMonitor.isOnline && !item.isAvailableOffline
    return NavigationLink(value: item) {
      HStack {
        Label(item.title.localized, systemImage: item.systemImage)
        if locked {
          Spacer()
          Image(systemName: "lock.fill").font(.caption2)
        }
      }
      .foregroundStyle(locked ? Color.PTV.subtitle : Color.PTV.text)
    }
    .disabled(locked)
    .listRowBackground(Color.PTV.background)
  }

  @ViewBuilder
  private var heroBackground: some View {
    ZStack {
      Color.PTV.background
      if let video = heroMedia?.videoURL, let url = URL(string: video) {
        CinematicBackdropVideo(
          url: url,
          isPlaying: heroMedia?.revealVideo == true,
          isMuted: heroMedia?.videoMuted != false
        ) {
          guard heroMedia?.videoURL == video else { return }
          withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.7)) {
            readyHeroVideoURL = video
          }
        }
        .id(video)
      }
      if let poster = heroMedia?.posterURL, !poster.isEmpty, let url = URL(string: poster) {
        CachedAsyncImage(url: url) { image in
          image.resizable().renderingMode(.original).aspectRatio(contentMode: .fill)
        } placeholder: {
          heroFallback
        }
        .opacity(shouldRevealHeroVideo ? 0 : 1)
      } else if heroMedia != nil {
        heroFallback
      }
      if let media = heroMedia {
        HeroBackdropScrim(media.strongTextScrim ? .strong : .standard, heroHeight: media.height)
          .frame(height: media.height)
          .frame(maxHeight: .infinity, alignment: .top)
      }
    }
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.7), value: shouldRevealHeroVideo)
    .clipped()
    .ignoresSafeArea()
  }

  private var heroFallback: some View {
    ZStack {
      LinearGradient(
        colors: [
          Color(red: 0.12, green: 0.16, blue: 0.23),
          Color(red: 0.07, green: 0.09, blue: 0.13),
          .black
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing)
      Image(systemName: "play.rectangle.on.rectangle")
        .font(.system(size: 72, weight: .ultraLight))
        .foregroundStyle(.white.opacity(0.08))
        .padding(.bottom, 120)
    }
  }

  private var shouldRevealHeroVideo: Bool {
    guard let media = heroMedia, media.revealVideo, let video = media.videoURL else { return false }
    return readyHeroVideoURL == video
  }

  private func updateHero(_ media: WindowHeroMedia?) {
    if media?.videoURL != heroMedia?.videoURL { readyHeroVideoURL = nil }
    withAnimation(reduceMotion || media == nil ? nil : .easeInOut(duration: 0.7)) {
      heroMedia = media
    }
  }

  private func clearHero() {
    heroMedia = nil
    readyHeroVideoURL = nil
  }

  private func select(_ item: SidebarItem) {
    switch item {
    case .search: selectedTab = .search
    case .watching: selectedTab = .watching
    case .new: selectedTab = .home
    case .history: selectedTab = .history
    default:
      selectedTab = .more
      morePath = [item]
    }
  }

  private func presentLayoutDetailIfRequested() {
    guard ProcessInfo.processInfo.environment["PTV_LAYOUT_DETAIL"] == "1",
          let contentID = ContentID(provider: .kinoPub, integerValue: 1)
    else { return }
    selectedTab = .home
    navigationState.homeRoutes = [.content(contentID)]
  }

  private func presentLayoutPlayerIfRequested() {
    guard !presentedLayoutPlayer,
          ProcessInfo.processInfo.environment["PTV_LAYOUT_PLAYER"] == "1",
          let item = LayoutPreviewContent.playerItem
    else { return }
    presentedLayoutPlayer = true
    openPlayer(item)
  }

  private func checkAuthorization() async {
    let environment = ProcessInfo.processInfo.environment
    guard environment["XCTestConfigurationFilePath"] == nil,
          environment["PTV_LAYOUT_PREVIEW"] != "1"
    else { return }
    await authState.check()
  }
}
#endif
