//
//  HeroBackdrop.swift
//
//
//  Shared cinematic hero header for Home and media detail screens: full-bleed artwork,
//  adaptive text scrims, optional video, and native split-view background extension.
//

import SwiftUI

public protocol BackdropVideoProviding: Sendable {
  @MainActor func video(
    url: URL,
    isPlaying: Bool,
    isMuted: Bool,
    onReady: @escaping () -> Void
  ) -> AnyView
}

public struct DisabledBackdropVideoProvider: BackdropVideoProviding {
  public init() {}
  public func video(
    url: URL,
    isPlaying: Bool,
    isMuted: Bool,
    onReady: @escaping () -> Void
  ) -> AnyView {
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

public enum HeroBackdropStyle: Sendable, Equatable {
  case standard
  case splitView

  public var usesNativeBackgroundExtension: Bool {
#if compiler(>=6.2)
    if case .splitView = self, #available(macOS 26.0, *) { return true }
#endif
    return false
  }
}

public enum HeroBackdropTreatment: Sendable {
  case standard
  case strong
}

public struct HeroBackdropScrim: View {
  private let treatment: HeroBackdropTreatment
  private let heroHeight: CGFloat
  private let fillsAvailableHeight: Bool

  public init(
    _ treatment: HeroBackdropTreatment,
    heroHeight: CGFloat,
    fillsAvailableHeight: Bool = false
  ) {
    self.treatment = treatment
    self.heroHeight = heroHeight
    self.fillsAvailableHeight = fillsAvailableHeight
  }

  public var body: some View {
    GeometryReader { proxy in
      switch treatment {
      case .standard:
        standardScrim
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
      case .strong:
        strongScrim
          .frame(
            width: proxy.size.width,
            height: fillsAvailableHeight ? proxy.size.height : heroHeight)
      }
    }
    .allowsHitTesting(false)
  }

  private var standardScrim: some View {
    LinearGradient(stops: [
      .init(color: .clear, location: 0),
      .init(color: .black.opacity(0.22), location: 0.42),
      .init(color: .black.opacity(0.82), location: 1),
    ], startPoint: .top, endPoint: .bottom)
      .frame(height: min(heroHeight * 0.76, 420))
  }

  private var strongScrim: some View {
    ZStack {
      LinearGradient(stops: [
        .init(color: .black.opacity(0.48), location: 0),
        .init(color: .black.opacity(0.52), location: 0.58),
        .init(color: .black.opacity(0.88), location: 1),
      ], startPoint: .top, endPoint: .bottom)
      LinearGradient(stops: [
        .init(color: .black.opacity(0.28), location: 0),
        .init(color: .black.opacity(0.12), location: 0.62),
        .init(color: .clear, location: 1),
      ], startPoint: .leading, endPoint: .trailing)
    }
  }
}

public struct HeroMuteButton: View {
  @Binding private var isMuted: Bool

  public init(isMuted: Binding<Bool>) {
    _isMuted = isMuted
  }

  public var body: some View {
    Button { isMuted.toggle() } label: {
      Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 32, height: 32)
        .background(Color.black.opacity(0.42), in: Circle())
        .overlay {
          Circle().stroke(Color.white.opacity(0.18), lineWidth: 0.5)
        }
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .help(isMuted ? "Turn on preview sound" : "Mute preview")
    .accessibilityLabel(isMuted ? "Turn on preview sound" : "Mute preview")
  }
}

public struct HeroBackdrop<Overlay: View>: View {

  private let imageURLs: [String]
  private let videoURL: String?
  private let height: CGFloat
  private let leadingScrim: Bool
  private let bottomScrim: Bool
  private let transparentBase: Bool
  private let extendsBackground: Bool
  private let videoMuted: Binding<Bool>?
  private let showsCarouselControls: Bool
  private let overlay: Overlay

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorSchemeContrast) private var colorSchemeContrast
  @Environment(\.kinoRemoteVideoPlaybackEnabled) private var remoteVideoPlaybackEnabled
  @Environment(\.kinoBackdropVideoProvider) private var videoProvider
  @State private var imageIndex = 0
  @State private var isHoveringControls = false
  @State private var artworkScale: CGFloat = 1
  @State private var internalVideoMuted = true

  public init(imageURL: String?,
              videoURL: String? = nil,
              height: CGFloat = 460,
              leadingScrim: Bool = false,
              bottomScrim: Bool = true,
              style: HeroBackdropStyle = .standard,
              transparentBase: Bool? = nil,
              videoMuted: Binding<Bool>? = nil,
              showsCarouselControls: Bool = true,
              @ViewBuilder overlay: () -> Overlay) {
    self.init(imageURLs: imageURL.map { [$0] } ?? [],
              videoURL: videoURL,
              height: height,
              leadingScrim: leadingScrim,
              bottomScrim: bottomScrim,
              style: style,
              transparentBase: transparentBase,
              videoMuted: videoMuted,
              showsCarouselControls: showsCarouselControls,
              overlay: overlay)
  }

  /// Creates a gently animated backdrop carousel. Empty and duplicate URLs are discarded.
  public init(imageURLs: [String],
              videoURL: String? = nil,
              height: CGFloat = 460,
              leadingScrim: Bool = false,
              bottomScrim: Bool = true,
              style: HeroBackdropStyle = .standard,
              transparentBase: Bool? = nil,
              videoMuted: Binding<Bool>? = nil,
              showsCarouselControls: Bool = true,
              @ViewBuilder overlay: () -> Overlay) {
    var seen = Set<String>()
    self.imageURLs = imageURLs.filter { !$0.isEmpty && seen.insert($0).inserted }
    self.videoURL = videoURL.flatMap { $0.isEmpty ? nil : $0 }
    self.height = height
    self.leadingScrim = leadingScrim
    self.bottomScrim = bottomScrim
    self.extendsBackground = style.usesNativeBackgroundExtension
    self.transparentBase = transparentBase ?? (style == .splitView && !self.extendsBackground)
    self.videoMuted = videoMuted
    self.showsCarouselControls = showsCarouselControls
    self.overlay = overlay()
  }

  public var body: some View {
    // A base view pinned to the available width keeps every layer (artwork, scrims,
    // and the bottom-leading overlay) anchored to the screen.
    extendedBackgroundStage
      .overlay(alignment: .topTrailing) {
        if !transparentBase, showsCarouselControls { carouselControls }
      }
      .overlay(alignment: .bottomLeading) {
        overlay
          .padding(.horizontal, AppleTVLayout.contentInset)
      }
      .frame(height: height)
      .allowsHitTesting(true)
      .task(id: imageURLs) { await runCarousel() }
  }

  private var backgroundStage: some View {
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
          videoProvider.video(url: url, isPlaying: true, isMuted: isVideoMuted, onReady: {})
        }
      }
      .overlay {
        if leadingScrim {
          HeroBackdropScrim(.strong, heroHeight: height)
        }
      }
      .overlay {
        // Compose artwork and fade first, then extend the finished hero beneath system controls.
        if bottomScrim {
          HeroBackdropScrim(.standard, heroHeight: height)
        }
      }
      // Clip the source artwork before extending it. Clipping after backgroundExtensionEffect()
      // would cut the generated leading copy off at NavigationSplitView's detail-column boundary.
      .clipped()
  }

  @ViewBuilder
  private var extendedBackgroundStage: some View {
#if compiler(>=6.2)
    if #available(macOS 26.0, iOS 26.0, tvOS 26.0, *) {
      backgroundStage
        .compositingGroup()
        .backgroundExtensionEffect(isEnabled: extendsBackground)
    } else {
      backgroundStage
    }
#else
    backgroundStage
#endif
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
          Button { toggleVideoMuted() } label: {
            Image(systemName: isVideoMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
              .frame(width: 28, height: 28)
              .contentShape(Rectangle())
          }
          .help(isVideoMuted ? "Turn on preview sound" : "Mute preview")
          .accessibilityLabel(isVideoMuted ? "Turn on preview sound" : "Mute preview")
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

  private var isVideoMuted: Bool {
    videoMuted?.wrappedValue ?? internalVideoMuted
  }

  private func toggleVideoMuted() {
    if let videoMuted {
      videoMuted.wrappedValue.toggle()
    } else {
      internalVideoMuted.toggle()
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
  private let isMuted: Bool
  private let onReady: () -> Void

  public init(
    url: URL,
    isPlaying: Bool = true,
    isMuted: Bool = true,
    onReady: @escaping () -> Void = {}
  ) {
    self.url = url
    self.isPlaying = isPlaying
    self.isMuted = isMuted
    self.onReady = onReady
  }

  @ViewBuilder
  public var body: some View {
    if remoteVideoPlaybackEnabled {
      videoProvider.video(url: url, isPlaying: isPlaying, isMuted: isMuted, onReady: onReady)
    } else {
      Color.clear
    }
  }
}
