//
//  PlayerView.swift
//  KinoPubAppleClient
//

import AVKit
import Foundation
import QuartzCore
import SwiftUI
import KinoPubUI

struct PlayerView: View {
  @StateObject private var playerManager: PlayerManager
  @StateObject private var surface = PlayerSurfaceBridge()
  @StateObject private var airPlayRoutes = AirPlayRouteAvailability()
  @Environment(\.dismiss) private var dismiss
  @Environment(\.appNotificationCenter) private var notificationCenter
  @Environment(\.kinoRemoteVideoPlaybackEnabled) private var remoteVideoPlaybackEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var controlsVisible = true
  @State private var hideControlsTask: Task<Void, Never>?
  @State private var isScrubbing = false
  @State private var scrubTime: TimeInterval = 0

  init(manager: @autoclosure @escaping () -> PlayerManager) {
    _playerManager = StateObject(wrappedValue: manager())
  }

  var body: some View {
    ZStack {
      if remoteVideoPlaybackEnabled {
        MacNativePlayer(
          player: playerManager.player,
          showsTrafficLights: controlsVisible || surface.isPictureInPictureActive,
          notificationCenter: notificationCenter,
          surface: surface)
      } else {
        Color.black
      }

      if surface.isPictureInPictureActive {
        pictureInPicturePlaceholder
      } else {
        playerChrome
      }
    }
    .background(Color.black)
    .ignoresSafeArea(.all)
    // Names the window for the Dock and Window menu, like TV.app. The titlebar is hidden, so this
    // never draws over the video — and SwiftUI wins over any AppKit `window.title` write.
    .navigationTitle(playerManager.playerTitle)
    .onContinuousHover { phase in
      if case .active = phase { revealControls() }
    }
    .onTapGesture { revealControls() }
    // Esc leaves fullscreen first — closing the window from under a fullscreen space would
    // dump the user onto an empty desktop.
    .onExitCommand { surface.isFullScreen ? surface.toggleFullScreen() : closePlayer() }
    .background { keyboardShortcuts }
    .onDisappear {
      hideControlsTask?.cancel()
      playerManager.stopPlayback()
    }
    .task {
      guard remoteVideoPlaybackEnabled else { return }
      await playerManager.startPlayback()
      scheduleControlsHide()
    }
    .onChange(of: playerManager.isPlaying) { playing in
      controlsVisible = true
      playing ? scheduleControlsHide() : hideControlsTask?.cancel()
    }
    .onChange(of: playerManager.shouldReturnToContent) { shouldReturn in
      if shouldReturn { closePlayer() }
    }
    .playbackErrorAlert(
      title: playerManager.playbackErrorTitle,
      error: $playerManager.playbackError,
      onDismiss: { closePlayer() })
  }

  private var keyboardShortcuts: some View {
    Group {
      Button {
        playerManager.togglePlayback()
        revealControls()
      } label: { EmptyView() }
        .keyboardShortcut(.space, modifiers: [])
      Button {
        playerManager.seek(by: -10)
        revealControls()
      } label: { EmptyView() }
        .keyboardShortcut(.leftArrow, modifiers: [])
      Button {
        playerManager.seek(by: 10)
        revealControls()
      } label: { EmptyView() }
        .keyboardShortcut(.rightArrow, modifiers: [])
    }
    .frame(width: 0, height: 0)
    .opacity(0)
  }

  private var playerChrome: some View {
    ZStack(alignment: .topLeading) {
      // Apple TV keeps the video unobscured in the middle and darkens only the control edges.
      LinearGradient(
        colors: [.black.opacity(0.34), .clear, .clear, .black.opacity(0.72)],
        startPoint: .top,
        endPoint: .bottom)
        .opacity(controlsVisible ? 1 : 0)
        .allowsHitTesting(false)

      VStack(spacing: 0) {
        topControls
        Spacer()
        if controlsVisible { centerControls }
        Spacer()
        if controlsVisible { bottomControls }
      }
      .padding(.horizontal, 40)
      .padding(.top, 28)
      .padding(.bottom, 30)
    }
    .foregroundStyle(.white)
    .tint(.white)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: controlsVisible)
  }

  private var topControls: some View {
    HStack {
      routingControls
      Spacer()
      HStack(spacing: 9) {
        Slider(
          value: Binding(
            get: { Double(playerManager.volume) },
            set: { playerManager.volume = Float($0); playerManager.isMuted = $0 == 0 }),
          in: 0...1)
          .frame(width: 112)
        Button {
          playerManager.isMuted.toggle()
        } label: {
          Image(systemName: playerManager.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
            .frame(width: 24, height: 28)
        }
        .buttonStyle(.plain)
      }
      .padding(.leading, 14)
      .padding(.trailing, 9)
      .frame(height: PlayerLayout.topCapsuleHeight)
      .playerGlassCapsule()
      .opacity(controlsVisible ? 1 : 0)
    }
    // Both top capsules ride just under the traffic lights, on TV.app's axis.
    .offset(y: PlayerLayout.topCapsuleOffset)
  }

  /// Picture in Picture, plus AirPlay when the network actually offers a receiver — matching how
  /// macOS only surfaces the route picker once a route exists.
  private var routingControls: some View {
    HStack(spacing: 0) {
      if surface.isPictureInPictureSupported {
        Button {
          surface.togglePictureInPicture()
          revealControls()
        } label: {
          Image(systemName: "pip")
            .frame(width: 34, height: 30)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!surface.isPictureInPicturePossible)
        .opacity(surface.isPictureInPicturePossible ? 1 : 0.4)
        .playerAuxiliaryHover(width: 34)
        .help("Picture in Picture".localized)
        .accessibilityLabel("Picture in Picture".localized)
      }
      if airPlayRoutes.hasRoutes {
        AirPlayRoutePicker()
          .frame(width: 34, height: 30)
          .playerAuxiliaryHover(width: 34)
          .help("AirPlay".localized)
      }
    }
    .foregroundStyle(.white.opacity(0.9))
    .font(.system(size: 15, weight: .medium))
    .padding(.horizontal, 8)
    .frame(height: PlayerLayout.topCapsuleHeight)
    .playerGlassCapsule()
    .opacity(controlsVisible ? 1 : 0)
    .allowsHitTesting(controlsVisible)
    .accessibilityHidden(!controlsVisible)
    // Only the pixels the capsule occupies; an empty capsule (no PiP, no routes) collapses away.
    .fixedSize()
  }

  /// PiP renders the video in its own floating window, so the player window has nothing to draw.
  private var pictureInPicturePlaceholder: some View {
    VStack(spacing: 14) {
      Image(systemName: "pip.fill")
        .font(.system(size: 40, weight: .regular))
      Text("Playing in Picture in Picture".localized)
        .font(.system(size: 15, weight: .medium))
      Button("Return".localized) { surface.togglePictureInPicture() }
        .buttonStyle(.plain)
        .padding(.horizontal, 18)
        .frame(height: 32)
        .playerGlassCapsule()
    }
    .foregroundStyle(.white.opacity(0.85))
  }

  private var centerControls: some View {
    HStack(spacing: 62) {
      transportButton(systemImage: "gobackward.10", size: 58) {
        playerManager.seek(by: -10)
      }
      transportButton(
        systemImage: playerManager.isPlaying ? "pause.fill" : "play.fill",
        size: 88,
        iconSize: 38
      ) {
        playerManager.togglePlayback()
      }
      transportButton(systemImage: "goforward.10", size: 58) {
        playerManager.seek(by: 10)
      }
    }
  }

  private var bottomControls: some View {
    VStack(alignment: .leading, spacing: 13) {
      HStack(alignment: .bottom) {
        VStack(alignment: .leading, spacing: 2) {
          if let subtitle = playerManager.playerSubtitle, !subtitle.isEmpty {
            Text(subtitle)
              .font(.system(size: 14, weight: .medium))
              .foregroundStyle(.white.opacity(0.82))
          }
          Text(playerManager.playerTitle)
            .font(.system(size: 25, weight: .bold))
            .lineLimit(1)
        }
        Spacer()
        auxiliaryControls
      }

      HStack(spacing: 12) {
        Text(formatTime(displayedTime))
          .frame(width: 52, alignment: .leading)
        Slider(
          value: Binding(
            get: { displayedTime },
            set: { scrubTime = $0; isScrubbing = true }),
          in: 0...max(playerManager.duration, 1),
          onEditingChanged: { editing in
            isScrubbing = editing
            if !editing { playerManager.seek(to: scrubTime) }
          })
          .tint(.white)
        Text("−\(formatTime(max(playerManager.duration - displayedTime, 0)))")
          .frame(width: 70, alignment: .trailing)
      }
      .font(.system(size: 13, weight: .medium).monospacedDigit())
    }
  }

  private var auxiliaryControls: some View {
    HStack(spacing: 4) {
      if !playerManager.audioOptions.isEmpty {
        Menu {
          ForEach(playerManager.audioOptions) { option in
            Button {
              playerManager.selectAudio(option.id)
            } label: {
              if option.id == playerManager.selectedAudioID {
                Label(option.title, systemImage: "checkmark")
              } else {
                Text(option.title)
              }
            }
          }
        } label: {
          PlayerAuxiliaryControlLabel(systemImage: "waveform", showsChevron: true)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .playerAuxiliaryHover(width: 42)
        .help("Audio".localized)
      }

      if !playerManager.subtitleOptions.isEmpty {
        Menu {
          Button {
            playerManager.selectSubtitle(nil)
          } label: {
            if playerManager.selectedSubtitleID == nil {
              Label("Off".localized, systemImage: "checkmark")
            } else {
              Text("Off".localized)
            }
          }
          Divider()
          ForEach(playerManager.subtitleOptions) { option in
            Button {
              playerManager.selectSubtitle(option.id)
            } label: {
              if option.id == playerManager.selectedSubtitleID {
                Label(option.title, systemImage: "checkmark")
              } else {
                Text(option.title)
              }
            }
          }
        } label: {
          PlayerAuxiliaryControlLabel(systemImage: "captions.bubble", showsChevron: true)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .playerAuxiliaryHover(width: 42)
        .help("Subtitles".localized)
      }

      if playerManager.hasPreviousEpisode {
        Button(action: playerManager.playPreviousEpisode) {
          PlayerAuxiliaryControlLabel(systemImage: "backward.end.fill")
        }
        .playerAuxiliaryHover(width: 34)
        .help("Previous Episode".localized)
      }
      if playerManager.hasNextEpisode {
        Button(action: playerManager.playNextEpisode) {
          PlayerAuxiliaryControlLabel(systemImage: "forward.end.fill")
        }
        .playerAuxiliaryHover(width: 34)
        .help("Next Episode".localized)
      }
      if playerManager.offersStreamQualitySelection {
        Menu {
          ForEach(StreamQuality.allCases) { quality in
            Button {
              playerManager.setStreamQuality(quality)
            } label: {
              if quality == playerManager.streamQuality {
                Label(quality.title, systemImage: "checkmark")
              } else {
                Text(quality.title)
              }
            }
          }
        } label: {
          PlayerAuxiliaryControlLabel(systemImage: "waveform.circle", showsChevron: true)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .playerAuxiliaryHover(width: 42)
        .help("Video Quality".localized)
      }
    }
    .buttonStyle(.plain)
    .font(.system(size: 15, weight: .medium))
    .frame(height: 38)
    .padding(.horizontal, 10)
    .playerGlassCapsule()
  }

  private func transportButton(
    systemImage: String,
    size: CGFloat,
    iconSize: CGFloat = 25,
    action: @escaping () -> Void
  ) -> some View {
    Button {
      action()
      revealControls()
    } label: {
      Image(systemName: systemImage)
        .font(.system(size: iconSize, weight: .medium))
        .frame(width: size, height: size)
        .playerGlassCircle()
        .contentShape(Circle())
        .playerHoverEffect()
    }
    .buttonStyle(.plain)
    .foregroundStyle(.white)
  }

  private var displayedTime: TimeInterval {
    isScrubbing ? scrubTime : playerManager.currentTime
  }

  private func formatTime(_ seconds: TimeInterval) -> String {
    let value = max(Int(seconds.rounded(.down)), 0)
    let hours = value / 3600
    let minutes = value % 3600 / 60
    let remaining = value % 60
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, remaining)
      : String(format: "%d:%02d", minutes, remaining)
  }

  private func revealControls() {
    controlsVisible = true
    scheduleControlsHide()
  }

  private func scheduleControlsHide() {
    hideControlsTask?.cancel()
    guard playerManager.isPlaying, !isScrubbing else { return }
    hideControlsTask = Task {
      try? await Task.sleep(for: .seconds(4))
      guard !Task.isCancelled else { return }
      controlsVisible = false
    }
  }

  /// Closes the player window itself — playback has no in-app "back" any more.
  private func closePlayer() {
    playerManager.stopPlayback()
    dismiss()
  }
}

/// Shared geometry for the window's overlay chrome, measured against TV.app's player window.
private enum PlayerLayout {
  /// Slimmer than the transport controls: roughly 2.2x the traffic lights' 16pt diameter.
  static let topCapsuleHeight: CGFloat = 36
  /// Puts the capsules' top edge ~40pt below the window top, clear of the traffic lights.
  static let topCapsuleOffset: CGFloat = 12
}

private extension View {
  func playerGlassCircle() -> some View {
    systemClearGlass(in: Circle())
  }

  func playerGlassCapsule() -> some View {
    systemClearGlass(in: Capsule())
  }

  func playerHoverEffect() -> some View {
    modifier(PlayerHoverEffect())
  }

  func playerAuxiliaryHover(width: CGFloat) -> some View {
    modifier(PlayerAuxiliaryHoverEffect(width: width))
  }
}

private struct PlayerAuxiliaryControlLabel: View {
  let systemImage: String
  var showsChevron = false

  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: systemImage)
      if showsChevron {
        Image(systemName: "chevron.down")
          .font(.system(size: 9, weight: .bold))
      }
    }
    .foregroundStyle(.white.opacity(0.9))
    .frame(width: showsChevron ? 42 : 34, height: 30)
    .contentShape(Capsule())
  }
}

private struct PlayerAuxiliaryHoverEffect: ViewModifier {
  let width: CGFloat
  @State private var hovering = false

  func body(content: Content) -> some View {
    content
      .frame(width: width, height: 30)
      .background(Capsule().fill(.white.opacity(hovering ? 0.18 : 0)))
      .contentShape(Capsule())
      .scaleEffect(hovering ? 1.08 : 1)
      .shadow(color: .white.opacity(hovering ? 0.2 : 0), radius: 7)
      .onHover { hovering = $0 }
      .animation(.easeOut(duration: 0.14), value: hovering)
  }
}

private struct PlayerHoverEffect: ViewModifier {
  @State private var hovering = false
  var scale: CGFloat = 1.08
  var addsHighlight = false

  func body(content: Content) -> some View {
    content
      .foregroundStyle(.white.opacity(hovering ? 1 : 0.9))
      .background {
        if addsHighlight {
          Circle().fill(.white.opacity(hovering ? 0.16 : 0))
        }
      }
      .scaleEffect(hovering ? scale : 1)
      .shadow(color: .white.opacity(hovering ? 0.18 : 0), radius: 8)
      .onHover { hovering = $0 }
      .animation(.easeOut(duration: 0.14), value: hovering)
  }
}
