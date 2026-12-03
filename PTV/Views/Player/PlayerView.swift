//
//  PlayerView.swift
//  PTV
//

import AVKit
import Foundation
import QuartzCore
import SwiftUI
import PTVUI

struct PlayerView: View {
  @StateObject private var playerManager: PlayerManager
  @StateObject private var surface = PlayerSurfaceBridge()
  @StateObject private var airPlayRoutes = AirPlayRouteAvailability()
  @Environment(\.dismiss) private var dismiss
  @Environment(\.appNotificationCenter) private var notificationCenter
  @Environment(\.kinoRemoteVideoPlaybackEnabled) private var remoteVideoPlaybackEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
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
#if os(iOS)
          .ignoresSafeArea()
#endif
      } else {
        previewPlayerBackdrop
      }

      if surface.isPictureInPictureActive {
        pictureInPicturePlaceholder
      } else {
        playerChrome
      }
    }
#if os(iOS)
    .background(Color.black.ignoresSafeArea())
#else
    .background(Color.black)
    .ignoresSafeArea(.all)
#endif
    // Names the window for the Dock and Window menu, like TV.app. The titlebar is hidden, so this
    // never draws over the video — and SwiftUI wins over any AppKit `window.title` write.
    .navigationTitle(playerManager.playerTitle)
    .onContinuousHover { phase in
      if case .active = phase { revealControls() }
    }
    .onTapGesture {
      controlsVisible ? hideControls() : revealControls()
    }
    // Esc leaves fullscreen first — closing the window from under a fullscreen space would
    // dump the user onto an empty desktop.
#if os(macOS)
    .onExitCommand { surface.isFullScreen ? surface.toggleFullScreen() : closePlayer() }
#endif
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
    .onChange(of: playerManager.playbackError) { error in
      // A failure must be seen: reveal the chrome (which carries the retry play button) even if
      // the controls had auto-hidden.
      if error != nil { revealControls() }
    }
  }

  private var previewPlayerBackdrop: some View {
    GeometryReader { proxy in
      CachedAsyncImage(url: LayoutPreviewContent.playerBackdropURL) { image in
        image
          .resizable()
          .aspectRatio(contentMode: surface.isVideoZoomed ? .fill : .fit)
      } placeholder: {
        Color.black
      }
      .frame(width: proxy.size.width, height: proxy.size.height)
      .clipped()
      .overlay(Color.black.opacity(0.18))
    }
    .ignoresSafeArea()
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

  @ViewBuilder
  private var playerChrome: some View {
#if os(iOS)
    MobilePlayerChromeLayout(
      controlsVisible: controlsVisible,
      reduceMotion: reduceMotion,
      top: { mobileTopControls },
      center: { centerControls },
      subtitles: { PlayerSubtitleOverlay(cue: playerManager.activeExternalSubtitleCue) },
      bottom: {
        bottomControls
          .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
      })
#else
    DesktopPlayerChromeLayout(
      controlsVisible: controlsVisible,
      reduceMotion: reduceMotion,
      top: { desktopTopControls },
      center: { centerControls },
      subtitles: { PlayerSubtitleOverlay(cue: playerManager.activeExternalSubtitleCue) },
      bottom: { bottomControls })
#endif
  }

#if os(iOS)
  private var mobileTopControls: some View {
    HStack(spacing: 12) {
      Button {
        closePlayer()
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 18, weight: .semibold))
          .frame(width: PlayerLayout.auxiliaryButtonSize, height: PlayerLayout.auxiliaryButtonSize)
      }
      .buttonStyle(.plain)
      .playerGlassCircle()
      .accessibilityLabel("Close".localized)

      if hasRoutingControls { routingControls }
      Spacer()
      Button {
        surface.toggleVideoZoom()
        revealControls()
      } label: {
        Image(systemName: surface.isVideoZoomed
          ? "arrow.down.right.and.arrow.up.left"
          : "arrow.up.left.and.arrow.down.right")
          .font(.system(size: 17, weight: .semibold))
          .frame(width: PlayerLayout.auxiliaryButtonSize, height: PlayerLayout.auxiliaryButtonSize)
      }
      .buttonStyle(.plain)
      .playerGlassCircle()
      .accessibilityLabel(surface.isVideoZoomed ? "Fit to Screen" : "Fill Screen")

      Button {
        playerManager.isMuted.toggle()
      } label: {
        Image(systemName: playerManager.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
          .font(.system(size: 18, weight: .semibold))
          .frame(width: PlayerLayout.speakerButtonWidth, height: PlayerLayout.speakerButtonHeight)
      }
      .buttonStyle(.plain)
      .playerGlassCircle()
      .accessibilityLabel(playerManager.isMuted ? "Unmute".localized : "Mute".localized)
    }
    .opacity(controlsVisible ? 1 : 0)
    .allowsHitTesting(controlsVisible)
    .accessibilityHidden(!controlsVisible)
    .offset(y: PlayerLayout.topCapsuleOffset)
  }
#else
  private var desktopTopControls: some View {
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
            .frame(width: PlayerLayout.speakerButtonWidth, height: PlayerLayout.speakerButtonHeight)
        }
        .buttonStyle(.plain)
      }
      .padding(.leading, 14)
      .padding(.trailing, 9)
      .frame(height: PlayerLayout.topCapsuleHeight)
      .playerGlassCapsule()
      .opacity(controlsVisible ? 1 : 0)
    }
    .offset(y: PlayerLayout.topCapsuleOffset)
  }
#endif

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
            .frame(width: PlayerLayout.auxiliaryButtonSize, height: PlayerLayout.auxiliaryButtonSize)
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
          .frame(width: PlayerLayout.auxiliaryButtonSize, height: PlayerLayout.auxiliaryButtonSize)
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

  private var hasRoutingControls: Bool {
    surface.isPictureInPictureSupported || airPlayRoutes.hasRoutes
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

  @ViewBuilder
  private var centerControls: some View {
    if let error = playerManager.playbackError {
      failedControls(error)
    } else {
      HStack(spacing: 62) {
        transportButton(
          systemImage: "gobackward.10",
          accessibilityLabel: "Back 10 seconds".localized,
          size: 58
        ) {
          playerManager.seek(by: -10)
        }
        transportButton(
          systemImage: playerManager.isPlaying ? "pause.fill" : "play.fill",
          accessibilityLabel: playerManager.isPlaying ? "Pause".localized : "Play".localized,
          size: 88,
          iconSize: 38
        ) {
          playerManager.togglePlayback()
        }
        transportButton(
          systemImage: "goforward.10",
          accessibilityLabel: "Forward 10 seconds".localized,
          size: 58
        ) {
          playerManager.seek(by: 10)
        }
      }
    }
  }

  /// Shown over the frozen frame after a playback failure (rate limits included). The play button
  /// retries from inside the player instead of dumping the user back to the media view.
  private func failedControls(_ message: String) -> some View {
    VStack(spacing: 16) {
      Image(systemName: "exclamationmark.triangle.fill")
        .font(.system(size: 28))
      Text(playerManager.playbackErrorTitle)
        .font(.system(size: 20, weight: .semibold))
      Text(message)
        .font(.system(size: 14))
        .foregroundStyle(.white.opacity(0.85))
        .multilineTextAlignment(.center)
      Text("Press Play to try again".localized)
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white.opacity(0.7))
      transportButton(
        systemImage: "play.fill",
        accessibilityLabel: "Retry playback".localized,
        size: 76,
        iconSize: 32
      ) {
        playerManager.retryPlayback()
      }
    }
    .frame(maxWidth: 440)
    .padding(.horizontal, 48)
    .padding(.vertical, 30)
    .playerGlassCapsule()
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
#if os(iOS)
        if hasAuxiliaryControls { auxiliaryControls }
#else
        auxiliaryControls
#endif
      }

      HStack(spacing: 12) {
        Text(formatTime(displayedTime))
          .frame(width: 52, alignment: .leading)
        Slider(
          value: Binding(
            get: { displayedTime },
            set: { scrubTime = $0 }),
          in: 0...max(playerManager.duration, 1),
          onEditingChanged: { editing in
            isScrubbing = editing
            if editing {
              hideControlsTask?.cancel()
              controlsVisible = true
            } else {
              playerManager.seek(to: scrubTime)
              scheduleControlsHide()
            }
          })
          .tint(.white)
          .accessibilityLabel("Playback position".localized)
          .accessibilityValue(
            "\(formatTime(displayedTime)) of \(formatTime(playerManager.duration))")
        Text("−\(formatTime(max(playerManager.duration - displayedTime, 0)))")
          .frame(width: 70, alignment: .trailing)
      }
      .font(.system(size: 13, weight: .medium).monospacedDigit())
    }
  }

  private var hasAuxiliaryControls: Bool {
    !playerManager.audioOptions.isEmpty
      || !playerManager.subtitleOptions.isEmpty
      || playerManager.externalSubtitleAvailable
      || !playerManager.externalSubtitleTracks.isEmpty
      || playerManager.translationOptions.contains(where: { $0.kind == .subtitles })
      || playerManager.hasPreviousEpisode
      || playerManager.hasNextEpisode
      || playerManager.offersStreamQualitySelection
  }

  private var auxiliaryControls: some View {
    HStack(spacing: 4) {
      PlayerAudioMenu(manager: playerManager)

      if !playerManager.subtitleOptions.isEmpty || playerManager.externalSubtitleAvailable
        || !playerManager.externalSubtitleTracks.isEmpty
        || playerManager.translationOptions.contains(where: { $0.kind == .subtitles }) {
        PlayerSubtitleMenu(manager: playerManager)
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
        PlayerQualityMenu(manager: playerManager)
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
    accessibilityLabel: String,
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
    .accessibilityLabel(accessibilityLabel)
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

  private func hideControls() {
    hideControlsTask?.cancel()
    controlsVisible = false
  }

  private func scheduleControlsHide() {
    hideControlsTask?.cancel()
    guard playerManager.isPlaying, !isScrubbing, !voiceOverEnabled else { return }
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

#if os(iOS)
private struct MobilePlayerChromeLayout<
  Top: View,
  Center: View,
  Subtitles: View,
  Bottom: View
>: View {
  let controlsVisible: Bool
  let reduceMotion: Bool
  @ViewBuilder let top: () -> Top
  @ViewBuilder let center: () -> Center
  @ViewBuilder let subtitles: () -> Subtitles
  @ViewBuilder let bottom: () -> Bottom

  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  var body: some View {
    ZStack {
      VStack(spacing: 0) {
        top()
        Spacer(minLength: 16)
        if controlsVisible { center() }
        Spacer(minLength: 16)
        if controlsVisible { bottom() }
      }
      .padding(.horizontal, horizontalSizeClass == .compact ? 32 : 48)
      .padding(.top, 28)
      .padding(.bottom, 30)

      subtitles()
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.horizontal, 32)
        .padding(.bottom, controlsVisible ? 118 : 32)
    }
    .foregroundStyle(.white)
    .tint(.white)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: controlsVisible)
  }
}
#else
private struct DesktopPlayerChromeLayout<
  Top: View,
  Center: View,
  Subtitles: View,
  Bottom: View
>: View {
  let controlsVisible: Bool
  let reduceMotion: Bool
  @ViewBuilder let top: () -> Top
  @ViewBuilder let center: () -> Center
  @ViewBuilder let subtitles: () -> Subtitles
  @ViewBuilder let bottom: () -> Bottom

  var body: some View {
    ZStack(alignment: .topLeading) {
      LinearGradient(
        colors: [.black.opacity(0.34), .clear, .clear, .black.opacity(0.72)],
        startPoint: .top,
        endPoint: .bottom)
        .opacity(controlsVisible ? 1 : 0)
        .allowsHitTesting(false)

      VStack(spacing: 0) {
        top()
        Spacer()
        if controlsVisible { center() }
        Spacer()
        subtitles()
        if controlsVisible { bottom() }
      }
      .padding(.horizontal, 40)
      .padding(.top, 28)
      .padding(.bottom, 30)
    }
    .foregroundStyle(.white)
    .tint(.white)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: controlsVisible)
  }
}
#endif

/// Shared geometry for the window's overlay chrome, measured against TV.app's player window.
private enum PlayerLayout {
#if os(iOS)
  static let topCapsuleHeight: CGFloat = 44
  static let auxiliaryButtonSize: CGFloat = 44
  static let speakerButtonWidth: CGFloat = 44
  static let speakerButtonHeight: CGFloat = 44
  static let topCapsuleOffset: CGFloat = 4
#else
  /// Slimmer than the transport controls: roughly 2.2x the traffic lights' 16pt diameter.
  static let topCapsuleHeight: CGFloat = 36
  static let auxiliaryButtonSize: CGFloat = 34
  static let speakerButtonWidth: CGFloat = 24
  static let speakerButtonHeight: CGFloat = 28
  /// Puts the capsules' top edge ~40pt below the window top, clear of the traffic lights.
  static let topCapsuleOffset: CGFloat = 12
#endif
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
}

extension View {
  func playerAuxiliaryHover(width: CGFloat) -> some View {
    modifier(PlayerAuxiliaryHoverEffect(width: width))
  }
}

struct PlayerAuxiliaryControlLabel: View {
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