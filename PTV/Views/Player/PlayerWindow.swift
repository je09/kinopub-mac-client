//
//  PlayerWindow.swift
//  PTV
//
//  Playback lives in its own window, like TV.app: the library window keeps its browsing state
//  while the player owns a separate, aspect-locked window. Starting new content while the window
//  is open swaps the item in place instead of opening a second player.
//

import Foundation
import SwiftUI
import PTVDomain

/// What to play, and with which queue — the value a library view hands to the player window.
struct PlaybackIntent: Hashable {
  let item: PlaybackItem
  let mode: WatchMode
  let episodeQueue: [PlaybackItem]

  init(item: PlaybackItem, mode: WatchMode = .media, episodeQueue: [PlaybackItem] = []) {
    self.item = item
    self.mode = mode
    self.episodeQueue = episodeQueue
  }
}

/// One playback run in the window. The identity is what swaps the player when new content starts:
/// re-requesting the *same* item (a second click on the same row) keeps the current run going
/// rather than restarting it.
struct PlayerWindowSession: Identifiable, Equatable {
  let id: UUID
  let intent: PlaybackIntent
}

/// App-lifetime state of the single player window. Holds only which content the window should be
/// playing; the `PlayerManager` itself is owned by the window's `PlayerView`.
@MainActor
final class PlayerWindowCoordinator: ObservableObject {
  @Published private(set) var session: PlayerWindowSession?

  /// Starts `intent`, or swaps the window to it. Re-requesting what is already playing is a no-op,
  /// so a second click on the same row does not restart it.
  func present(_ intent: PlaybackIntent) {
    guard session?.intent != intent else { return }
    session = PlayerWindowSession(id: UUID(), intent: intent)
  }

  /// Called when the player window closes, so a later reopen does not resurrect stale playback.
  func windowClosed() {
    session = nil
  }
}

// MARK: - Opening the window

/// Environment action used by every "play" affordance. Views stay unaware of both the window
/// identifier and the coordinator.
struct OpenPlayerAction {
  private let handler: (PlaybackIntent) -> Void

  init(handler: @escaping (PlaybackIntent) -> Void) {
    self.handler = handler
  }

  func callAsFunction(_ intent: PlaybackIntent) {
    handler(intent)
  }

  func callAsFunction(_ item: PlaybackItem, mode: WatchMode = .media, queue: [PlaybackItem] = []) {
    handler(PlaybackIntent(item: item, mode: mode, episodeQueue: queue))
  }
}

private struct OpenPlayerActionKey: EnvironmentKey {
  static let defaultValue = OpenPlayerAction { _ in }
}

extension EnvironmentValues {
  var openPlayer: OpenPlayerAction {
    get { self[OpenPlayerActionKey.self] }
    set { self[OpenPlayerActionKey.self] = newValue }
  }
}

extension View {
  /// Wires `openPlayer` to the real window. Applied once, around the library window's content.
  func playerWindowPresentation(_ coordinator: PlayerWindowCoordinator) -> some View {
    modifier(PlayerWindowPresentation(coordinator: coordinator))
  }
}

private struct PlayerWindowPresentation: ViewModifier {
  @ObservedObject var coordinator: PlayerWindowCoordinator
#if os(macOS)
  @Environment(\.openWindow) private var openWindow
#endif

  @ViewBuilder
  func body(content: Content) -> some View {
#if os(macOS)
    content.environment(
      \.openPlayer,
       OpenPlayerAction { intent in
         coordinator.present(intent)
         openWindow(id: PlayerWindowScene.identifier)
       })
#else
    content
      .environment(\.openPlayer, OpenPlayerAction(handler: coordinator.present))
      .fullScreenCover(
        item: Binding(
          get: { coordinator.session },
          set: { if $0 == nil { coordinator.windowClosed() } })
      ) { _ in
        PlayerWindowContent(coordinator: coordinator)
      }
#endif
  }
}

// MARK: - Window content

enum PlayerWindowScene {
  static let identifier = "player"
  /// Only a floor for the aspect-locked window; the real size comes from the video's natural size.
  static let minimumSize = CGSize(width: 480, height: 270)
  static let fallbackSize = CGSize(width: 1280, height: 720)
}

/// Root view of the player window. Rebuilding on `session.id` is what gives new content a fresh
/// `PlayerManager` (and tears the previous one down through `PlayerView.onDisappear`).
struct PlayerWindowContent: View {
  @ObservedObject var coordinator: PlayerWindowCoordinator

  @Environment(\.dismiss) private var dismiss
  @Environment(\.featureFactories) private var injectedFeatures
  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()
      if let session = coordinator.session {
        PlayerView(
          manager: features.media.makePlayerManager(
            item: session.intent.item,
            mode: session.intent.mode,
            episodeQueue: session.intent.episodeQueue))
          .id(session.id)
      }
    }
#if os(macOS)
    .ignoresSafeArea(.all)
    .frame(
      minWidth: PlayerWindowScene.minimumSize.width,
      minHeight: PlayerWindowScene.minimumSize.height)
#endif
    // macOS restores this window on relaunch, and the Window menu can reopen it; without content
    // it has nothing to show, so it closes itself again rather than sitting there black.
    .onAppear { if coordinator.session == nil { dismiss() } }
    .onDisappear { coordinator.windowClosed() }
  }
}
