//
//  KinoPubAppleClientApp.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 17.07.2023.
//

import AppKit
import SwiftUI
import KinoPubKit
import KinoPubUI

enum WindowMetrics {
  static let minimum = CGSize(width: 900, height: 600)
  static let preferred = CGSize(width: 1280, height: 800)
}

@main
struct KinoPubAppleClientApp: App {

  @StateObject private var navigationState: NavigationState
  @StateObject private var errorHandler: ErrorHandler
  @StateObject private var authState: AuthState
  @StateObject private var networkMonitor: NetworkMonitor
  @StateObject private var sectionVisibility: SectionVisibilityStore
  @StateObject private var windowSettings: WindowSettings
  @StateObject private var appearanceSettings: AppearanceSettings
  @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

  /// Composition root: every service is created here once and injected into the view tree.
  private let dependencies: AppDependencies

  init() {
    let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    let dependencies = isRunningTests ? AppDependencies.preview() : AppDependencies.make()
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
    // A blank scene title falls back to the bundle name in AppKit. Use an invisible title so a
    // navigation destination without its own title never displays the default “KinoPub” label.
    WindowGroup("\u{200B}") {
      RootView()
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
      KinoPubCommands(navigationState: navigationState)
    }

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
  }
}

private struct KinoPubCommands: Commands {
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
