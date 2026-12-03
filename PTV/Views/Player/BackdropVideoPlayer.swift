import AVFoundation
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import PTVUI
import SwiftUI

struct AppBackdropVideoProvider: BackdropVideoProviding {
  func video(
    url: URL,
    isPlaying: Bool,
    isMuted: Bool,
    onReady: @escaping () -> Void
  ) -> AnyView {
    AnyView(LoopingBackdropVideo(
      url: url,
      isPlaying: isPlaying,
      isMuted: isMuted,
      onReady: onReady))
  }
}

@MainActor
final class PreviewPlaybackCoordinator {
  static let shared = PreviewPlaybackCoordinator()

  private(set) var hasExclusivePlayback = false
  private var stopHandlers: [ObjectIdentifier: () -> Void] = [:]
  private var resumeHandlers: [ObjectIdentifier: () -> Void] = [:]

  private init() {}

  func register(
    _ owner: AnyObject,
    stop: @escaping () -> Void,
    resume: @escaping () -> Void
  ) {
    stopHandlers[ObjectIdentifier(owner)] = stop
    resumeHandlers[ObjectIdentifier(owner)] = resume
  }

  func unregister(_ owner: AnyObject) {
    stopHandlers[ObjectIdentifier(owner)] = nil
    resumeHandlers[ObjectIdentifier(owner)] = nil
  }

  func beginExclusivePlayback() {
    hasExclusivePlayback = true
    Array(stopHandlers.values).forEach { $0() }
  }

  /// Releases exclusive playback and tells suspended cinematic backdrops to resume. SwiftUI does not
  /// re-invoke `updateNSView` when the player pops (the view's inputs are unchanged), so the
  /// backdrop must be restarted explicitly — otherwise the hero stays frozen after returning.
  func endExclusivePlayback() {
    hasExclusivePlayback = false
    Array(resumeHandlers.values).forEach { $0() }
  }
}

#if os(macOS)
private struct LoopingBackdropVideo: NSViewRepresentable {
  let url: URL
  let isPlaying: Bool
  let isMuted: Bool
  let onReady: () -> Void

  func makeNSView(context: Context) -> BackdropVideoView {
    let view = BackdropVideoView()
    view.onReady = onReady
    view.configure(url: url)
    view.setPlaying(isPlaying)
    view.setMuted(isMuted)
    return view
  }

  func updateNSView(_ view: BackdropVideoView, context: Context) {
    view.onReady = onReady
    view.configure(url: url)
    view.setPlaying(isPlaying)
    view.setMuted(isMuted)
  }

  static func dismantleNSView(_ view: BackdropVideoView, coordinator: Void) {
    view.unregisterPreview()
    view.stop()
  }
}

private final class BackdropVideoView: NSView {
  private let playerLayer = AVPlayerLayer()
  private var player: AVQueuePlayer?
  private var looper: AVPlayerLooper?
  private var currentURL: URL?
  private var readyObservation: NSKeyValueObservation?
  private var didReportReady = false
  private var isPlaying = false
  private var desiredPlaying = false
  private var isMuted = true
  private var volumeFadeTask: Task<Void, Never>?
  var onReady: () -> Void = {}

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    playerLayer.backgroundColor = NSColor.clear.cgColor
    layer?.addSublayer(playerLayer)
    readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.new]) { [weak self] layer, _ in
      guard layer.isReadyForDisplay else { return }
      Task { @MainActor [weak self] in
        guard let self, !didReportReady else { return }
        didReportReady = true
        onReady()
      }
    }
  }

  required init?(coder: NSCoder) { nil }

  override func layout() {
    super.layout()
    playerLayer.frame = bounds
    playerLayer.videoGravity = .resizeAspectFill
  }

  func configure(url: URL) {
    PreviewPlaybackCoordinator.shared.register(
      self,
      stop: { [weak self] in self?.suspend() },
      resume: { [weak self] in self?.resume() })
    guard !PreviewPlaybackCoordinator.shared.hasExclusivePlayback else {
      suspend()
      return
    }
    guard currentURL != url else { return }
    teardownPlayer()
    currentURL = url
    didReportReady = false
    let item = AVPlayerItem(url: url)
    item.preferredForwardBufferDuration = 5
    item.canUseNetworkResourcesForLiveStreamingWhilePaused = false
    let player = AVQueuePlayer()
    player.isMuted = isMuted
    player.volume = isMuted ? 0 : 1
    player.actionAtItemEnd = .none
    player.automaticallyWaitsToMinimizeStalling = true
    self.player = player
    looper = AVPlayerLooper(player: player, templateItem: item)
    playerLayer.player = player
  }

  func unregisterPreview() {
    PreviewPlaybackCoordinator.shared.unregister(self)
  }

  func setMuted(_ muted: Bool) {
    guard muted != isMuted else { return }
    isMuted = muted
    volumeFadeTask?.cancel()
    guard let player else { return }

    if !muted {
      player.isMuted = false
    }
    fadeVolume(of: player, to: muted ? 0 : 1, muteWhenFinished: muted)
  }

  private func fadeVolume(of player: AVQueuePlayer, to target: Float, muteWhenFinished: Bool) {
    let start = player.volume
    let steps = 12
    volumeFadeTask = Task { @MainActor [weak self, weak player] in
      for step in 1...steps {
        try? await Task.sleep(for: .milliseconds(25))
        guard !Task.isCancelled, let self, let player, self.player === player else { return }
        let progress = Float(step) / Float(steps)
        player.volume = start + (target - start) * progress
      }
      guard let self, let player, self.player === player else { return }
      if muteWhenFinished { player.isMuted = true }
      self.volumeFadeTask = nil
    }
  }

  func setPlaying(_ playing: Bool) {
    desiredPlaying = playing
    guard playing != isPlaying else { return }
    if playing && !PreviewPlaybackCoordinator.shared.hasExclusivePlayback {
      player?.play()
    } else {
      player?.pause()
    }
  }

  /// Exclusive playback started: pause in place and keep the URL/player so the backdrop can resume
  /// exactly where it was instead of being torn down and rebuilt.
  private func suspend() {
    player?.pause()
    isPlaying = false
  }

  /// Exclusive playback ended. Called explicitly by the coordinator because SwiftUI will not
  /// re-invoke `updateNSView` with unchanged inputs after the player route pops.
  private func resume() {
    guard desiredPlaying,
          !PreviewPlaybackCoordinator.shared.hasExclusivePlayback
    else { return }
    if player == nil, let url = currentURL {
      // The player was torn down (e.g. while the screen was dismantled); rebuild it.
      configure(url: url)
    }
    player?.play()
    isPlaying = true
  }

  func stop() {
    volumeFadeTask?.cancel()
    volumeFadeTask = nil
    teardownPlayer()
    isMuted = true
    currentURL = nil
    desiredPlaying = false
  }

  private func teardownPlayer() {
    player?.pause()
    looper?.disableLooping()
    looper = nil
    player = nil
    playerLayer.player = nil
    isPlaying = false
  }
}
#else
private struct LoopingBackdropVideo: UIViewRepresentable {
  let url: URL
  let isPlaying: Bool
  let isMuted: Bool
  let onReady: () -> Void

  func makeUIView(context: Context) -> BackdropVideoView {
    let view = BackdropVideoView()
    view.onReady = onReady
    view.configure(url: url)
    view.setPlaying(isPlaying)
    view.setMuted(isMuted)
    return view
  }

  func updateUIView(_ view: BackdropVideoView, context: Context) {
    view.onReady = onReady
    view.configure(url: url)
    view.setPlaying(isPlaying)
    view.setMuted(isMuted)
  }

  static func dismantleUIView(_ view: BackdropVideoView, coordinator: Void) {
    view.unregisterPreview()
    view.stop()
  }
}

private final class BackdropVideoView: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }

  private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
  private var player: AVQueuePlayer?
  private var looper: AVPlayerLooper?
  private var currentURL: URL?
  private var readyObservation: NSKeyValueObservation?
  private var desiredPlaying = false
  var onReady: () -> Void = {}

  override init(frame: CGRect) {
    super.init(frame: frame)
    playerLayer.videoGravity = .resizeAspectFill
    readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.new]) { [weak self] layer, _ in
      guard layer.isReadyForDisplay else { return }
      Task { @MainActor [weak self] in self?.onReady() }
    }
  }

  required init?(coder: NSCoder) { nil }

  func configure(url: URL) {
    PreviewPlaybackCoordinator.shared.register(
      self,
      stop: { [weak self] in self?.player?.pause() },
      resume: { [weak self] in if self?.desiredPlaying == true { self?.player?.play() } })
    guard currentURL != url else { return }
    stopPlayer()
    currentURL = url
    let player = AVQueuePlayer()
    player.isMuted = true
    player.actionAtItemEnd = .none
    self.player = player
    looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    playerLayer.player = player
  }

  func unregisterPreview() { PreviewPlaybackCoordinator.shared.unregister(self) }
  func setMuted(_ muted: Bool) { player?.isMuted = muted }
  func setPlaying(_ playing: Bool) {
    desiredPlaying = playing
    playing && !PreviewPlaybackCoordinator.shared.hasExclusivePlayback ? player?.play() : player?.pause()
  }
  func stop() {
    stopPlayer()
    currentURL = nil
    desiredPlaying = false
  }
  private func stopPlayer() {
    player?.pause()
    looper?.disableLooping()
    looper = nil
    player = nil
    playerLayer.player = nil
  }
}
#endif
