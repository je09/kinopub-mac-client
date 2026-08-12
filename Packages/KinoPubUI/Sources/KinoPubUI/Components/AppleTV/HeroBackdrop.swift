//
//  HeroBackdrop.swift
//
//
//  Apple TV-style cinematic hero header: full-bleed backdrop with a frosted/gradient
//  fade into the background and an overlay slot for title / metadata / actions.
//

import SwiftUI

public protocol BackdropVideoProviding: Sendable {
  @MainActor func video(url: URL, isPlaying: Bool, onReady: @escaping () -> Void) -> AnyView
}

public struct DisabledBackdropVideoProvider: BackdropVideoProviding {
  public init() {}
  public func video(url: URL, isPlaying: Bool, onReady: @escaping () -> Void) -> AnyView {
    AnyView(Color.clear)
  }
}

private struct BackdropVideoProviderKey: EnvironmentKey {
  static let defaultValue: any BackdropVideoProviding = DisabledBackdropVideoProvider()
}

private struct RemoteVideoPlaybackEnabledKey: EnvironmentKey {
  static let defaultValue = false
}

public extension EnvironmentValues {
  var kinoBackdropVideoProvider: any BackdropVideoProviding {
    get { self[BackdropVideoProviderKey.self] }
    set { self[BackdropVideoProviderKey.self] = newValue }
  }

  /// Remote video construction is opt-in so previews and isolated view tests are network-proof.
  var kinoRemoteVideoPlaybackEnabled: Bool {
    get { self[RemoteVideoPlaybackEnabledKey.self] }
    set { self[RemoteVideoPlaybackEnabledKey.self] = newValue }
  }
}

public struct HeroBackdrop<Overlay: View>: View {

  private let imageURLs: [String]
  private let videoURL: String?
  private let height: CGFloat
  private let tallBlur: Bool
  private let blurReduction: CGFloat
  private let leadingScrim: Bool
  private let bottomScrim: Bool
  private let transparentBase: Bool
  private let overlay: Overlay

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorSchemeContrast) private var colorSchemeContrast
  @Environment(\.kinoRemoteVideoPlaybackEnabled) private var remoteVideoPlaybackEnabled
  @Environment(\.kinoBackdropVideoProvider) private var videoProvider
  @State private var imageIndex = 0
  @State private var isHoveringControls = false
  @State private var artworkScale: CGFloat = 1
  @State private var videoPaused = false

  public init(imageURL: String?,
              videoURL: String? = nil,
              height: CGFloat = 460,
              tallBlur: Bool = false,
              blurReduction: CGFloat = 0,
              leadingScrim: Bool = false,
              bottomScrim: Bool = true,
              transparentBase: Bool = false,
              @ViewBuilder overlay: () -> Overlay) {
    self.init(imageURLs: imageURL.map { [$0] } ?? [],
              videoURL: videoURL,
              height: height,
              tallBlur: tallBlur,
              blurReduction: blurReduction,
              leadingScrim: leadingScrim,
              bottomScrim: bottomScrim,
              transparentBase: transparentBase,
              overlay: overlay)
  }

  /// Creates a gently animated backdrop carousel. Empty and duplicate URLs are discarded.
  public init(imageURLs: [String],
              videoURL: String? = nil,
              height: CGFloat = 460,
              tallBlur: Bool = false,
              blurReduction: CGFloat = 0,
              leadingScrim: Bool = false,
              bottomScrim: Bool = true,
              transparentBase: Bool = false,
              @ViewBuilder overlay: () -> Overlay) {
    var seen = Set<String>()
    self.imageURLs = imageURLs.filter { !$0.isEmpty && seen.insert($0).inserted }
    self.videoURL = videoURL.flatMap { $0.isEmpty ? nil : $0 }
    self.height = height
    self.tallBlur = tallBlur
    self.blurReduction = blurReduction
    self.leadingScrim = leadingScrim
    self.bottomScrim = bottomScrim
    self.transparentBase = transparentBase
    self.overlay = overlay()
  }

  public var body: some View {
    // A base view pinned to the available width keeps every layer (artwork, scrims,
    // and the bottom-leading overlay) anchored to the screen.
    (transparentBase ? Color.clear : Color.KinoPub.background)
      .frame(maxWidth: .infinity)
      .frame(height: height)
      // A trailer and poster are mutually exclusive. Layering a translucent video over artwork
      // produces ghosted faces/titles whenever their compositions differ.
      .overlay {
        if !transparentBase && playableVideoURL == nil { animatedArtwork }
      }
      .overlay {
        if !transparentBase, let url = playableVideoURL {
          videoProvider.video(url: url, isPlaying: !videoPaused, onReady: {})
        }
      }
      .overlay {
        if leadingScrim { leadingTextScrim }
      }
      .overlay(alignment: .bottom) {
        // Keep this in the scrolling hero even when its media is rendered at window level. It
        // follows the title during scrolling/rubber-banding, so the text never outruns its scrim.
        if bottomScrim { textLegibilityGradient }
      }
      .overlay(alignment: .topTrailing) {
        if !transparentBase { carouselControls }
      }
      .overlay(alignment: .bottomLeading) {
        overlay
          .padding(.horizontal, 36)
          .padding(.bottom, 16)
      }
      .frame(height: height)
      .clipped()
      .allowsHitTesting(true)
      .task(id: imageURLs) { await runCarousel() }
  }

  /// Detail heroes can contain several lines of text reaching well above the normal bottom fade.
  /// Keep a dark baseline across the full stage, then strengthen it behind the leading content.
  /// This also works when the artwork itself is rendered at the window level (`transparentBase`).
  private var leadingTextScrim: some View {
    ZStack {
      LinearGradient(stops: [
        .init(color: .black.opacity(0.48), location: 0),
        .init(color: .black.opacity(0.52), location: 0.58),
        .init(color: .black.opacity(0.88), location: 1)
      ], startPoint: .top, endPoint: .bottom)

      LinearGradient(stops: [
        .init(color: .black.opacity(0.28), location: 0),
        .init(color: .black.opacity(0.12), location: 0.62),
        .init(color: .clear, location: 1)
      ], startPoint: .leading, endPoint: .trailing)
    }
    .allowsHitTesting(false)
  }

  /// A full-width vertical scrim—not a text-sized pill—keeps every hero overlay readable over
  /// bright artwork while preserving the unobscured upper image.
  private var textLegibilityGradient: some View {
    LinearGradient(stops: [
      .init(color: .clear, location: 0),
      .init(color: .black.opacity(0.22), location: 0.42),
      .init(color: .black.opacity(0.82), location: 1)
    ], startPoint: .top, endPoint: .bottom)
      .frame(maxWidth: .infinity)
      .frame(height: min(height * 0.76, 420))
      .allowsHitTesting(false)
  }

  private var playableVideoURL: URL? {
    guard remoteVideoPlaybackEnabled, !reduceMotion, let videoURL, !videoURL.isEmpty else { return nil }
    return URL(string: videoURL)
  }

  private var currentImageURL: String? {
    guard imageURLs.indices.contains(imageIndex) else { return imageURLs.first }
    return imageURLs[imageIndex]
  }

  private var animatedArtwork: some View {
    ZStack {
      CachedAsyncImage(url: URL(string: currentImageURL ?? "")) { image in
        image
          .resizable()
          .renderingMode(.original)
          .aspectRatio(contentMode: .fill)
      } placeholder: {
        Color.KinoPub.skeleton
      }
      .id(currentImageURL)
      .transition(.opacity)
      .scaleEffect(artworkScale)
    }
    .animation(reduceMotion ? nil : .easeInOut(duration: 1.1), value: imageIndex)
    .onAppear { animateArtwork() }
    .onChange(of: imageIndex) { _ in animateArtwork() }
  }

  @ViewBuilder
  private var carouselControls: some View {
    if imageURLs.count > 1 || (remoteVideoPlaybackEnabled && videoURL != nil) {
      HStack(spacing: 10) {
        if remoteVideoPlaybackEnabled, videoURL != nil, !reduceMotion {
          Button { videoPaused.toggle() } label: {
            Image(systemName: videoPaused ? "play.fill" : "pause.fill")
              .frame(width: 28, height: 28)
              .contentShape(Rectangle())
          }
          .help(videoPaused ? "Play preview" : "Pause preview")
          .accessibilityLabel(videoPaused ? "Play preview" : "Pause preview")
        }
        if imageURLs.count > 1 {
          Button { selectPrevious() } label: {
            Image(systemName: "chevron.left")
              .frame(width: 28, height: 28)
              .contentShape(Rectangle())
          }
          .accessibilityLabel("Previous backdrop")
          Text("\(imageIndex + 1) / \(imageURLs.count)")
            .font(.caption.monospacedDigit())
            .frame(minWidth: 34)
          Button { selectNext() } label: {
            Image(systemName: "chevron.right")
              .frame(width: 28, height: 28)
              .contentShape(Rectangle())
          }
          .accessibilityLabel("Next backdrop")
        }
      }
      .buttonStyle(.plain)
      .foregroundStyle(.white)
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .systemGlass(in: Capsule())
      .opacity(colorSchemeContrast == .increased || isHoveringControls ? 1 : 0.72)
      .onHover { hovering in
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
          isHoveringControls = hovering
        }
      }
      .padding(16)
      .accessibilityElement(children: .contain)
      .accessibilityLabel("Backdrop carousel")
    }
  }

  @MainActor
  private func runCarousel() async {
    if !imageURLs.indices.contains(imageIndex) { imageIndex = 0 }
    guard imageURLs.count > 1, !reduceMotion else { return }
    while !Task.isCancelled {
      try? await Task.sleep(for: .seconds(6))
      guard !Task.isCancelled else { return }
      selectNext()
    }
  }

  private func selectPrevious() {
    guard !imageURLs.isEmpty else { return }
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.1)) {
      imageIndex = (imageIndex - 1 + imageURLs.count) % imageURLs.count
    }
  }

  private func selectNext() {
    guard !imageURLs.isEmpty else { return }
    withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.1)) {
      imageIndex = (imageIndex + 1) % imageURLs.count
    }
  }

  private func animateArtwork() {
    artworkScale = 1
    guard !reduceMotion else { return }
    withAnimation(.linear(duration: 6)) { artworkScale = 1.035 }
  }
}

/// A control-free, muted, looping video intended for a full-window cinematic backdrop.
public struct CinematicBackdropVideo: View {
  @Environment(\.kinoRemoteVideoPlaybackEnabled) private var remoteVideoPlaybackEnabled
  @Environment(\.kinoBackdropVideoProvider) private var videoProvider

  private let url: URL
  private let isPlaying: Bool
  private let onReady: () -> Void

  public init(url: URL, isPlaying: Bool = true, onReady: @escaping () -> Void = {}) {
    self.url = url
    self.isPlaying = isPlaying
    self.onReady = onReady
  }

  @ViewBuilder
  public var body: some View {
    if remoteVideoPlaybackEnabled {
      videoProvider.video(url: url, isPlaying: isPlaying, onReady: onReady)
    } else {
      Color.clear
    }
  }
}
