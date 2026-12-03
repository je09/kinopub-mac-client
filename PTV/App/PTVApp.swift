//
//  PTVApp.swift
//  PTV
//

import SwiftUI
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import PTVKit
import PTVUI

enum WindowMetrics {
  static let minimum = CGSize(width: 900, height: 600)
  static let preferred = CGSize(width: 1280, height: 800)
}

@main
struct PTVApp: App {

  @StateObject private var navigationState: NavigationState
  @StateObject private var errorHandler: ErrorHandler
  @StateObject private var authState: AuthState
  @StateObject private var networkMonitor: NetworkMonitor
  @StateObject private var sectionVisibility: SectionVisibilityStore
  @StateObject private var windowSettings: WindowSettings
  @StateObject private var appearanceSettings: AppearanceSettings
#if os(macOS)
  @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
#else
  @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
#endif

  /// Composition root: every service is created here once and injected into the view tree.
  private let dependencies: AppDependencies

  init() {
    let environment = ProcessInfo.processInfo.environment
    let usesPreviewDependencies = environment["XCTestConfigurationFilePath"] != nil
      || environment["PTV_LAYOUT_PREVIEW"] == "1"
    let dependencies = usesPreviewDependencies ? AppDependencies.preview() : AppDependencies.make()
    self.dependencies = dependencies
    _navigationState = StateObject(wrappedValue: dependencies.navigationState)
    _errorHandler = StateObject(wrappedValue: dependencies.errorHandler)
    _authState = StateObject(wrappedValue: dependencies.authState)
    _networkMonitor = StateObject(wrappedValue: dependencies.networkMonitor)
    _appearanceSettings = StateObject(wrappedValue: dependencies.appearanceSettings)
    _windowSettings = StateObject(wrappedValue: dependencies.windowSettings)
    _sectionVisibility = StateObject(wrappedValue: dependencies.sectionVisibility)
    delegate.imageCacheMaintenance = dependencies.imageCacheActions.purgeExpiredIfNeeded
  }

  var body: some Scene {
#if os(macOS)
    // Give the native window a real identity for the Dock's window list and Window menu. Individual
    // destinations still own the visible navigation title inside the content hierarchy.
    WindowGroup("pTV") {
      RootView()
        .playerWindowPresentation(dependencies.playerWindowCoordinator)
        .environment(\.featureFactories, dependencies.featureFactories)
        .environment(\.kinoImageLoader, dependencies.imageLoader)
        .environment(\.kinoBackdropVideoProvider, AppBackdropVideoProvider())
        .environment(
          \.kinoRemoteVideoPlaybackEnabled,
          dependencies.remoteVideoPlaybackEnabled)
        .environment(\.appNotificationCenter, dependencies.notificationCenter)
        .environmentObject(navigationState)
        .environmentObject(authState)
        .environmentObject(errorHandler)
        .environmentObject(networkMonitor)
        .environmentObject(appearanceSettings)
        .environmentObject(dependencies.homeBrowseSettings)
        .environmentObject(sectionVisibility)
        .environmentObject(dependencies.accountProfile)
        .environment(\.libraryViewState, dependencies.libraryState)
        .environmentObject(dependencies.libraryState)
        .onAppear { windowSettings.updateWindowLevel() }
        // Register this device's name once authorized, so it isn't listed as "unknown".
        .task(id: authState.userState) {
          if authState.userState == .authorized {
            dependencies.accountProfile.fetch()
            await dependencies.registerAuthorizedDevice()
          } else {
            dependencies.accountProfile.reset()
          }
        }
        // Ask once for permission to post download-complete notifications.
        .task {
          // Hosted unit tests launch the app process; never prompt for system permissions there.
          guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
          await dependencies.requestDownloadNotificationPermission()
        }
        .frame(
          minWidth: WindowMetrics.minimum.width,
          minHeight: WindowMetrics.minimum.height)
    }
    .defaultSize(
      width: WindowMetrics.preferred.width,
      height: WindowMetrics.preferred.height
    )
    .windowResizability(.contentMinSize)
    .commands {
      SidebarCommands()
      PTVCommands(navigationState: navigationState)
    }

    // One player window for the whole app (TV.app behaviour): starting new content while it is
    // open swaps the item in place. `Window` — not `WindowGroup` — is what makes that single
    // instance structural instead of something the coordinator has to police.
    Window("Player".localized, id: PlayerWindowScene.identifier) {
      PlayerWindowContent(coordinator: dependencies.playerWindowCoordinator)
        .environment(\.featureFactories, dependencies.featureFactories)
        .environment(
          \.kinoRemoteVideoPlaybackEnabled,
          dependencies.remoteVideoPlaybackEnabled)
        .environment(\.appNotificationCenter, dependencies.notificationCenter)
        .environment(\.libraryViewState, dependencies.libraryState)
        .environmentObject(dependencies.libraryState)
        .environmentObject(navigationState)
    }
    // Titlebar-less like TV.app's player: the traffic lights float over the video at the tight
    // inset a toolbar-less window gives them, and `PlayerView` fades them with the rest of the
    // chrome. Keep the style here — hiding the toolbar from inside the view removes the buttons.
    .windowStyle(.hiddenTitleBar)
    .defaultSize(
      width: PlayerWindowScene.fallbackSize.width,
      height: PlayerWindowScene.fallbackSize.height)
    // The window resizes itself to the video's natural size on load and stays aspect-locked from
    // there (see `PlayerSurfaceView.applyVideoSize`); this only keeps SwiftUI's floor in play.
    .windowResizability(.contentMinSize)
    .commandsRemoved()

    Settings {
      SettingsView(
        imageCache: dependencies.imageCacheActions,
        model: dependencies.featureFactories.profile.makePreferencesSettingsModel())
        .environment(\.featureFactories, dependencies.featureFactories)
        .environmentObject(windowSettings)
        .environmentObject(appearanceSettings)
        .environmentObject(dependencies.homeBrowseSettings)
        .environmentObject(sectionVisibility)
        .tint(appearanceSettings.accent.color)
        .accentColor(appearanceSettings.accent.color)
    }
#else
    WindowGroup {
      RootView()
        .playerWindowPresentation(dependencies.playerWindowCoordinator)
        .environment(\.featureFactories, dependencies.featureFactories)
        .environment(\.kinoImageLoader, dependencies.imageLoader)
        .environment(\.kinoBackdropVideoProvider, AppBackdropVideoProvider())
        .environment(
          \.kinoRemoteVideoPlaybackEnabled,
          dependencies.remoteVideoPlaybackEnabled)
        .environment(\.appNotificationCenter, dependencies.notificationCenter)
        .environmentObject(navigationState)
        .environmentObject(authState)
        .environmentObject(errorHandler)
        .environmentObject(networkMonitor)
        .environmentObject(appearanceSettings)
        .environmentObject(dependencies.homeBrowseSettings)
        .environmentObject(sectionVisibility)
        .environmentObject(dependencies.accountProfile)
        .environment(\.libraryViewState, dependencies.libraryState)
        .environmentObject(dependencies.libraryState)
        .preferredColorScheme(.dark)
        .task(id: authState.userState) {
          if authState.userState == .authorized {
            dependencies.accountProfile.fetch()
            await dependencies.registerAuthorizedDevice()
            guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
            await dependencies.requestDownloadNotificationPermission()
          } else {
            dependencies.accountProfile.reset()
          }
        }
    }
#endif
  }
}

#if os(macOS)
private struct PTVCommands: Commands {
  @ObservedObject var navigationState: NavigationState

  var body: some Commands {
    CommandMenu("Navigate") {
      Button("Home".localized) { navigationState.sidebarSelection = .new }
        .keyboardShortcut("1", modifiers: .command)
      Button("Search".localized) { navigationState.sidebarSelection = .search }
        .keyboardShortcut("f", modifiers: .command)
      Button("Watching".localized) { navigationState.sidebarSelection = .watching }
        .keyboardShortcut("2", modifiers: .command)
      Button("Bookmarks".localized) { navigationState.sidebarSelection = .bookmarks }
        .keyboardShortcut("3", modifiers: .command)
      Button("History".localized) { navigationState.sidebarSelection = .history }
        .keyboardShortcut("4", modifiers: .command)
      Button("Downloads".localized) { navigationState.sidebarSelection = .downloads }
        .keyboardShortcut("5", modifiers: .command)
      Divider()
      Button("Profile".localized) { navigationState.sidebarSelection = .profile }
        .keyboardShortcut("6", modifiers: .command)
    }
  }
}
#endif
