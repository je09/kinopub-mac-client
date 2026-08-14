//
//  SidebarView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 11.08.2023.
//

import AppKit
import Foundation
import SwiftUI
import KinoPubUI
import KinoPubKit

private struct WindowHeroScrollOffsetKey: EnvironmentKey {
  static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
  var windowHeroScrollOffset: CGFloat {
    get { self[WindowHeroScrollOffsetKey.self] }
    set { self[WindowHeroScrollOffsetKey.self] = newValue }
  }
}

extension View {
  @ViewBuilder
  func windowHeroScrollTracking(_ action: @escaping (CGFloat) -> Void) -> some View {
    if #available(macOS 15.0, *) {
      onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, offset in
        action(-offset)
      }
    } else {
      self
    }
  }

  @ViewBuilder
  func legacyWindowHeroOffset(_ value: CGFloat) -> some View {
    if #available(macOS 26.0, *) {
      self
    } else {
      preference(key: WindowHeroOffsetPreferenceKey.self, value: value)
    }
  }
}

struct WindowHeroScrollScrim: View {
  let minY: CGFloat

  static func progress(minY: CGFloat) -> CGFloat {
    min(max(-minY / 48, 0), 1)
  }

  static func tintOpacity(minY: CGFloat) -> CGFloat {
    0.3 * progress(minY: minY)
  }

  /// Current sidebar propagation policy, extracted so the Home/native-extension regression can be
  /// tested independently of AppKit rendering.
  static func sidebarOffset(hasWindowHeroMedia _: Bool, minY: CGFloat) -> CGFloat {
    // Retained for the pre-macOS 26 fallback. Home can extend artwork without WindowHeroMedia.
    minY
  }

  static func showsWindowScrim(hasWindowHeroMedia _: Bool, minY: CGFloat) -> Bool {
    // Home on macOS 26 has no WindowHeroMedia because the artwork uses native background
    // extension. Scroll state alone controls the full-window edge treatment.
    minY < 0
  }

  @ViewBuilder
  var body: some View {
#if compiler(>=6.2)
    if #available(macOS 26.0, *) {
      EmptyView()
    } else {
      legacyScrim
    }
#else
    legacyScrim
#endif
  }

  @ViewBuilder
  private var legacyScrim: some View {
    let progress = Self.progress(minY: minY)
    if progress > 0 {
      ZStack {
        Rectangle()
          .fill(.ultraThinMaterial)
          .opacity(progress)
        LinearGradient(
          colors: [
            .black.opacity(Self.tintOpacity(minY: minY)),
            .black.opacity(0.12 * progress),
            .clear,
          ],
          startPoint: .top,
          endPoint: .bottom)
      }
      .mask {
        LinearGradient(
          colors: [.black, .black.opacity(0.72), .clear],
          startPoint: .top,
          endPoint: .bottom)
      }
      .frame(height: 112)
      .ignoresSafeArea(.container, edges: .top)
      .allowsHitTesting(false)
    }
  }
}

struct SidebarView: View {
  private let visualTestDetail: AnyView?

  init() {
    visualTestDetail = nil
  }

  init<Detail: View>(visualTestDetail: Detail) {
    self.visualTestDetail = AnyView(visualTestDetail)
  }
  
  @Environment(\.featureFactories) private var injectedFeatures
  @Environment(\.appNotificationCenter) private var notificationCenter
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }
  @EnvironmentObject var navigationState: NavigationState
  @EnvironmentObject var errorHandler: ErrorHandler
  @EnvironmentObject var authState: AuthState
  @EnvironmentObject var networkMonitor: NetworkMonitor
  
  @State private var sectionBeforeOffline: SidebarItem?
  @State private var showReconnected = false
  @State private var windowHeroMedia: WindowHeroMedia?
  @State private var windowHeroMinY: CGFloat = 0
  @State private var readyHeroVideoURL: String?
  @State private var reconnectTask: Task<Void, Never>?
  
  var body: some View {
    // Show auth as full-window content (not a modal sheet): a macOS sheet disables the window's
    // close button, trapping the user on the activation screen with no way to quit the app.
    if authState.shouldShowAuthentication, visualTestDetail == nil {
      authSheet
    } else {
      mainContent
    }
  }
  
  private var mainContent: some View {
    // Every section's detail NavigationStack now uses the shared `Route` element type, so the
    // NavigationSplitView detail column reconciles cleanly across section switches (no
    // AnyNavigationPath.comparisonTypeMismatch). That means no per-selection `.id` hack — the
    // sidebar keeps its identity, scroll position, and selection animation.
    NavigationSplitView(columnVisibility: $navigationState.columnVisibility) {
      sidebarContent
    } detail: {
      detailContent
    }
    .background {
      ZStack {
        Color.KinoPub.background
        
        if let video = windowHeroMedia?.videoURL, let url = URL(string: video) {
          CinematicBackdropVideo(
            url: url,
            isPlaying: windowHeroMedia?.revealVideo == true,
            isMuted: windowHeroMedia?.videoMuted != false
          ) {
            Task { @MainActor in
              await Task.yield()
              guard windowHeroMedia?.videoURL == video else { return }
              withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.7)) {
                readyHeroVideoURL = video
              }
            }
          }
          .id(video)
        }
        
        if let poster = windowHeroMedia?.posterURL {
          CachedAsyncImage(url: URL(string: poster)) { image in
            image
              .resizable()
              .renderingMode(.original)
              .aspectRatio(contentMode: .fill)
          } placeholder: {
            Color.KinoPub.background
          }
          .id(poster)
          .transition(.opacity)
          .opacity(shouldRevealHeroVideo ? 0 : 1)
        }
        
        if let media = windowHeroMedia {
          windowHeroTextGradient(height: media.height, strong: media.strongTextScrim)
        }

        WindowHeroScrollScrim(minY: windowHeroMinY)
          .frame(maxHeight: .infinity, alignment: .top)
      }
      .animation(
        reduceMotion || windowHeroMedia == nil ? nil : .easeInOut(duration: 0.7),
        value: windowHeroMedia?.posterURL)
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.7), value: shouldRevealHeroVideo)
      .clipped()
      .ignoresSafeArea()
    }
    // NavigationSplitView hosts its sidebar on a separate material surface. Pass the offset into
    // that subtree so it can draw the same edge scrim above (not behind) its system material.
    .environment(
      \.windowHeroScrollOffset,
      WindowHeroScrollScrim.sidebarOffset(
        hasWindowHeroMedia: windowHeroMedia != nil,
        minY: windowHeroMinY))
    // SwiftUI preferences don't reliably escape a NavigationSplitView column on macOS 26. Give
    // scrolling detail screens a direct, deferred path to the window-owned hero state.
    .environment(\.windowHeroScrollBinding, $windowHeroMinY)
    .onPreferenceChange(WindowHeroMediaPreferenceKey.self) { media in
      Task { @MainActor in
        await Task.yield()
        updateWindowHero(media)
      }
    }
    .onPreferenceChange(WindowHeroOffsetPreferenceKey.self) { minY in
      guard #unavailable(macOS 15.0), minY != windowHeroMinY else { return }
      Task { @MainActor in
        await Task.yield()
        windowHeroMinY = minY
      }
    }
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: networkMonitor.isOnline)
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: showReconnected)
    .onChange(of: networkMonitor.isOnline) { online in
      handleConnectivityChange(online: online)
    }
    .onChange(of: navigationState.sidebarSelection) { selection in
      if !networkMonitor.isOnline, let selection, !selection.isAvailableOffline {
        navigationState.sidebarSelection = .downloads
        return
      }
      readyHeroVideoURL = nil
      windowHeroMedia = nil
      windowHeroMinY = 0
    }
    // Tapping a download notification selects the Downloads section.
    .onReceive(notificationCenter.publisher(for: .openDownloads)) { _ in
      navigationState.sidebarSelection = .downloads
    }
    .environmentObject(navigationState)
    .environmentObject(errorHandler)
    .onDisappear { reconnectTask?.cancel() }
    .task {
      // Hosted unit tests launch the app; avoid keychain access and token refresh in that process.
      guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
      await authState.check()
    }
  }
  
  @ViewBuilder
  private var sidebarContent: some View {
    if #available(macOS 26.0, *) {
      Sidebar(selection: $navigationState.sidebarSelection)
        .toolbar(removing: .sidebarToggle)
        // On macOS 26 an entirely empty sidebar toolbar initially chooses the wrong titlebar
        // composition. A native spacer keeps that toolbar present without drawing a glass item.
        .toolbar {
          ToolbarSpacer(.fixed, placement: .navigation)
        }
    } else if #available(macOS 14.0, *) {
      Sidebar(selection: $navigationState.sidebarSelection)
        .toolbar(removing: .sidebarToggle)
    } else {
      Sidebar(selection: $navigationState.sidebarSelection)
    }
  }

  @ViewBuilder
  private var detailContent: some View {
    if let visualTestDetail {
      visualTestDetail
    } else {
      SidebarNavigationDetail(selection: $navigationState.sidebarSelection)
        // Keep the offline banner inside the detail column so it never covers the sidebar.
        .safeAreaInset(edge: .top, spacing: 0) {
          if let banner = bannerState {
            OfflineBanner(tone: banner.tone, title: banner.title)
          }
        }
    }
  }

  private var shouldRevealHeroVideo: Bool {
    guard let media = windowHeroMedia, media.revealVideo, let video = media.videoURL else { return false }
    return readyHeroVideoURL == video
  }

  private func updateWindowHero(_ media: WindowHeroMedia?) {
    if media?.videoURL != windowHeroMedia?.videoURL { readyHeroVideoURL = nil }
    withAnimation(reduceMotion || media == nil ? nil : .easeInOut(duration: 0.7)) {
      windowHeroMedia = media
    }
  }
  
  /// Pre-macOS 26 fallback. It reuses the same treatment as the native detail-column hero.
  private func windowHeroTextGradient(height: CGFloat, strong: Bool) -> some View {
    HeroBackdropScrim(strong ? .strong : .standard, heroHeight: height)
      .frame(height: height)
      .frame(maxHeight: .infinity, alignment: .top)
  }
  
  // MARK: - Offline mode
  
  private var bannerState: (tone: OfflineBanner.Tone, title: String)? {
    if !networkMonitor.isOnline {
      return (.warning, "You're offline — your downloads are available".localized)
    }
    if showReconnected {
      return (.success, "Back online".localized)
    }
    return nil
  }
  
  private func handleConnectivityChange(online: Bool) {
    reconnectTask?.cancel()
    if !online {
      showReconnected = false
      let current = navigationState.sidebarSelection ?? .new
      if !current.isAvailableOffline { sectionBeforeOffline = current }
      navigationState.sidebarSelection = .downloads
    } else {
      showReconnected = true
      if navigationState.downloadsRoutes.isEmpty, let previous = sectionBeforeOffline {
        navigationState.sidebarSelection = previous
      }
      sectionBeforeOffline = nil
      reconnectTask = Task { @MainActor in
        try? await Task.sleep(for: .seconds(2.5))
        guard !Task.isCancelled else { return }
        showReconnected = false
      }
    }
  }
  
  var authSheet: some View {
    AuthView(model: features.auth.makeModel())
  }
  
}

struct SideBarView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return SidebarView()
      .appPreviewEnvironment(dependencies)
  }
}
