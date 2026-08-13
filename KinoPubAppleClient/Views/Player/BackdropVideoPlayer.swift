import AppKit
import AVFoundation
import KinoPubUI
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

  private init() {}

  func register(_ owner: AnyObject, stop: @escaping () -> Void) {
    stopHandlers[ObjectIdentifier(owner)] = stop
  }

  func unregister(_ owner: AnyObject) {
    stopHandlers[ObjectIdentifier(owner)] = nil
  }

  func beginExclusivePlayback() {
    hasExclusivePlayback = true
    Array(stopHandlers.values).forEach { $0() }
  }

  func endExclusivePlayback() {
    hasExclusivePlayback = false
  }
}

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
  private var isMuted = true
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
    PreviewPlaybackCoordinator.shared.register(self) { [weak self] in self?.stop() }
    guard !PreviewPlaybackCoordinator.shared.hasExclusivePlayback else {
      stop()
      return
    }
    guard currentURL != url else { return }
    stop()
    currentURL = url
    didReportReady = false
    let item = AVPlayerItem(url: url)
    item.preferredForwardBufferDuration = 5
    item.canUseNetworkResourcesForLiveStreamingWhilePaused = false
    let player = AVQueuePlayer()
    player.isMuted = true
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
    player?.isMuted = muted
  }

  func setPlaying(_ playing: Bool) {
    guard playing != isPlaying else { return }
    isPlaying = playing
    if playing && !PreviewPlaybackCoordinator.shared.hasExclusivePlayback {
      player?.play()
    } else {
      player?.pause()
    }
  }

  func stop() {
    player?.pause()
    looper?.disableLooping()
    looper = nil
    player = nil
    playerLayer.player = nil
    isPlaying = false
    isMuted = true
    currentURL = nil
  }
}
