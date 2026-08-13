//
//  RootView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 17.07.2023.
//

import SwiftUI
import KinoPubUI
import KinoPubKit

/// Stable identifiers for UI automation and accessibility regression tests. Keep these semantic;
/// they deliberately describe user-visible regions/states rather than view implementation details.
enum AccessibilityID {
  static let authScreen = "auth.screen"
  static let authLoading = "auth.device-code.loading"
  static let authCode = "auth.device-code.value"
  static let authActivation = "auth.open-activation"
  static let authStatus = "auth.status"
  static let homeScreen = "home.screen"
  static let homeLoading = "home.loading"
  static let detailScreen = "detail.screen"
  static let bookmarkPicker = "detail.bookmark-picker"
  static let searchScreen = "search.screen"
  static let searchDiscovery = "search.discovery"
  static let searchLiveResults = "search.live-results"
  static let searchCommittedResults = "search.committed-results"
  static let searchPartialFailure = "search.partial-failure"
  static let playerError = "player.error"
}

private struct SectionEmbeddedKey: EnvironmentKey {
  static let defaultValue = false
}

private struct LibraryViewStateKey: EnvironmentKey {
  static let defaultValue: LibraryViewState? = nil
}

/// The active hero visual, rendered behind the entire split view so poster or trailer continues
/// beneath the translucent sidebar instead of starting at the column divider.
struct WindowHeroMedia: Equatable {
  let posterURL: String?
  let videoURL: String?
  let revealVideo: Bool
  let videoMuted: Bool
  let height: CGFloat
  /// Keeps the detail-page text scrim fixed to the window during scroll rubber-banding.
  let strongTextScrim: Bool
}

struct WindowHeroMediaPreferenceKey: PreferenceKey {
  static let defaultValue: WindowHeroMedia? = nil
  
  static func reduce(value: inout WindowHeroMedia?, nextValue: () -> WindowHeroMedia?) {
    value = nextValue() ?? value
  }
}

struct WindowHeroOffsetPreferenceKey: PreferenceKey {
  static let defaultValue: CGFloat = 0

  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
    value = nextValue()
  }
}

enum WindowHeroPolicy {
  static let homeHeight: CGFloat = 620
  static let titlebarClearance: CGFloat = 80

  static func isVisible(minY: CGFloat, height: CGFloat) -> Bool {
    minY + height > titlebarClearance
  }
}

extension EnvironmentValues {
  var sectionEmbedded: Bool {
    get { self[SectionEmbeddedKey.self] }
    set { self[SectionEmbeddedKey.self] = newValue }
  }

  /// Optional projection for leaf status badges. Unlike `@EnvironmentObject`, a temporarily
  /// detached context-menu/transition subtree degrades gracefully instead of terminating the app.
  var libraryViewState: LibraryViewState? {
    get { self[LibraryViewStateKey.self] }
    set { self[LibraryViewStateKey.self] = newValue }
  }
}

extension View {
  func moreBackButton() -> some View { self }
  
  /// Supplies one explicit, side-effect-free dependency graph to a preview. Requiring the fixture
  /// argument prevents a preview from silently inheriting production services or a second copy of
  /// app-owned state.
  func appPreviewEnvironment(_ dependencies: AppDependencies) -> some View {
    environmentObject(dependencies.navigationState)
      .environmentObject(dependencies.authState)
      .environmentObject(dependencies.errorHandler)
      .environmentObject(dependencies.networkMonitor)
      .environmentObject(dependencies.appearanceSettings)
      .environmentObject(dependencies.homeBrowseSettings)
      .environmentObject(dependencies.sectionVisibility)
      .environmentObject(dependencies.accountProfile)
      .environment(\.featureFactories, dependencies.featureFactories)
      .environment(\.kinoImageLoader, dependencies.imageLoader)
      .environment(
        \.kinoRemoteVideoPlaybackEnabled,
        dependencies.remoteVideoPlaybackEnabled)
      .environment(\.appNotificationCenter, dependencies.notificationCenter)
      .environment(\.libraryViewState, dependencies.libraryState)
      .environmentObject(dependencies.libraryState)
  }
}

struct RootView: View {
  @EnvironmentObject private var appearance: AppearanceSettings
  
  var body: some View {
    SidebarView()
      .kinoWindowChrome()
      .tint(appearance.accent.color)
    // Custom drawing uses `Color.accentColor`; keep it synchronized with native control tint.
      .accentColor(appearance.accent.color)
  }
}

struct RootView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return RootView()
      .appPreviewEnvironment(dependencies)
  }
}
