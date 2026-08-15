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
  @Environment(\.dismiss) private var dismiss
  @Environment(\.appNotificationCenter) private var notificationCenter
  @Environment(\.kinoRemoteVideoPlaybackEnabled) private var remoteVideoPlaybackEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @EnvironmentObject var navigationState: NavigationState
  @State private var columnVisibilityBeforePlayback: NavigationSplitViewVisibility?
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
          title: playerManager.playerTitle,
          streamQuality: playerManager.streamQuality,
          maximumStreamResolution: playerManager.maximumStreamResolution,
          showsQualityControl: playerManager.offersStreamQualitySelection,
          showsTrafficLights: controlsVisible,
          notificationCenter: notificationCenter,
          onQualityChange: playerManager.setStreamQuality)
      } else {
        Color.black
      }

      playerChrome
    }
    .background(Color.black)
    .ignoresSafeArea(.all)
    .cinematicPlayerChrome()
    .onContinuousHover { phase in
      if case .active = phase { revealControls() }
    }
    .onTapGesture { revealControls() }
    .onExitCommand { closePlayer() }
    .background { keyboardShortcuts }
    .onDisappear {
      hideControlsTask?.cancel()
      playerManager.stopPlayback()
      restoreSidebarAfterPlayback()
    }
    .task {
      guard remoteVideoPlaybackEnabled else { return }
      hideSidebarForPlayback()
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
        PlayerSubtitleOverlay(cue: playerManager.activeExternalSubtitleCue)
        if controlsVisible { bottomControls }
      }
      .padding(.horizontal, 40)
      .padding(.top, 28)
      .padding(.bottom, 30)

      // Unlike TV.app's detached window this route retains Back, but it follows the same auto-hide
      // lifecycle as the rest of the playback controls.
      Button(action: closePlayer) {
        Image(systemName: "chevron.left")
          .font(.system(size: 18, weight: .semibold))
          .frame(width: 44, height: 44)
          .playerGlassCircle()
          .contentShape(Circle())
          .playerHoverEffect()
      }
      .buttonStyle(.plain)
      .foregroundStyle(.white)
      // Align the button's center with the bottom title's leading edge and keep it clear of the
      // traffic lights above.
      .padding(.leading, 18)
      .padding(.top, 52)
      .opacity(controlsVisible ? 1 : 0)
      .allowsHitTesting(controlsVisible)
      .accessibilityHidden(!controlsVisible)
      .accessibilityLabel("Back".localized)
    }
    .foregroundStyle(.white)
    .tint(.white)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: controlsVisible)
  }

  private var topControls: some View {
    HStack {
      // Reserve the Back button's footprint; the real Back remains visible above the fading chrome.
      Color.clear.frame(width: 44, height: 44)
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
      .frame(height: 44)
      .playerGlassCapsule()
      .opacity(controlsVisible ? 1 : 0)
    }
    // Keep the top-right volume capsule on the same horizontal axis as Back, below the titlebar.
    .offset(y: 24)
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

      if !playerManager.subtitleOptions.isEmpty || playerManager.externalSubtitleAvailable
        || playerManager.translationOptions.contains(where: \.isSubtitled) {
        Menu {
          Button {
            playerManager.selectSubtitle(nil)
            playerManager.setExternalSubtitlesEnabled(false)
          } label: {
            if playerManager.selectedSubtitleID == nil && !playerManager.externalSubtitlesEnabled {
              Label("Off".localized, systemImage: "checkmark")
            } else {
              Text("Off".localized)
            }
          }
          Divider()
          if playerManager.externalSubtitleAvailable {
            Button {
              playerManager.setExternalSubtitlesEnabled(true)
            } label: {
              if playerManager.externalSubtitlesEnabled {
                Label("Subtitles".localized, systemImage: "checkmark")
              } else {
                Text("Subtitles".localized)
              }
            }
          }
          // Provider subtitled renditions (Anime365): one entry per translation language.
          ForEach(playerManager.translationOptions.filter(\.isSubtitled)) { option in
            Button {
              playerManager.selectTranslation(option.id)
            } label: {
              if playerManager.selectedTranslationID == option.id {
                Label(subtitleTranslationTitle(option), systemImage: "checkmark")
              } else {
                Text(subtitleTranslationTitle(option))
              }
            }
          }
          ForEach(playerManager.subtitleOptions) { option in
            Button {
              playerManager.selectSubtitle(option.id)
              playerManager.setExternalSubtitlesEnabled(false)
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