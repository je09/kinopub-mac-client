//
//  PlayerView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 3.08.2023.
//

import Foundation
import SwiftUI
import AVKit
import QuartzCore
import KinoPubUI

struct PlayerView: View {
  
  @StateObject private var playerManager: PlayerManager
  @Environment(\.dismiss) private var dismiss
  @Environment(\.appNotificationCenter) private var notificationCenter
  @Environment(\.kinoRemoteVideoPlaybackEnabled) private var remoteVideoPlaybackEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EnvironmentObject var navigationState: NavigationState
  @State private var columnVisibilityBeforePlayback: NavigationSplitViewVisibility?
  
  init(manager: @autoclosure @escaping () -> PlayerManager) {
    _playerManager = StateObject(wrappedValue: manager())
  }
  
  var body: some View {
    // Native macOS player (AVKit): floating controls, scrubber, volume, fullscreen, and PiP.
    Group {
      if remoteVideoPlaybackEnabled {
        MacNativePlayer(
          player: playerManager.player,
          title: playerManager.playerTitle,
          streamQuality: playerManager.streamQuality,
          maximumStreamResolution: playerManager.maximumStreamResolution,
          showsQualityControl: playerManager.offersStreamQualitySelection,
          notificationCenter: notificationCenter,
          onQualityChange: playerManager.setStreamQuality)
      } else {
        Color.black
      }
    }
    // The window titlebar is a transient overlay; video fills its reserved safe area beneath it.
    .ignoresSafeArea(.all)
    .cinematicPlayerChrome()
    .onExitCommand { closePlayer() }
    .task {
      guard remoteVideoPlaybackEnabled else { return }
      hideSidebarForPlayback()
      await playerManager.startPlayback()
    }
    .onChange(of: playerManager.shouldReturnToContent) { shouldReturn in
      if shouldReturn { closePlayer() }
    }
    .onDisappear {
      playerManager.stopPlayback()
      restoreSidebarAfterPlayback()
    }
    .playbackErrorAlert(
      title: playerManager.playbackErrorTitle,
      error: $playerManager.playbackError,
      onDismiss: { closePlayer() })
  }
  
  private func closePlayer() {
    playerManager.stopPlayback()
    restoreSidebarAfterPlayback()
    dismiss()
  }
  
  private func hideSidebarForPlayback() {
    guard columnVisibilityBeforePlayback == nil else { return }
    columnVisibilityBeforePlayback = navigationState.columnVisibility
    navigationState.columnVisibility = .detailOnly
  }
  
  private func restoreSidebarAfterPlayback() {
    guard let previous = columnVisibilityBeforePlayback else { return }
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
      navigationState.columnVisibility = previous
    }
    columnVisibilityBeforePlayback = nil
  }
}
