import AVFoundation
import Foundation

@MainActor
final class AVPlayerController {
  let player: AVPlayer

  var onRateChange: ((Float) -> Void)?
  var onTimeControlStatusChange: ((AVPlayer.TimeControlStatus) -> Void)?
  var onItemReady: ((AVPlayerItem) -> Void)?
  var onItemFailure: ((AVPlayerItem) -> Void)?
  var onItemFinished: (() -> Void)?
  var onMediaSelectionChange: ((AVPlayerItem) -> Void)?
  var onPeriodicTime: ((TimeInterval) -> Void)?
  var onPlaybackTime: ((TimeInterval, TimeInterval) -> Void)?
  var onSubtitleTime: ((TimeInterval) -> Void)?

  private let notificationCenter: NotificationCenter
  private var rateObservation: NSKeyValueObservation?
  private var timeControlObservation: NSKeyValueObservation?
  private var statusObservation: NSKeyValueObservation?
  private var mediaSelectionObserver: NSObjectProtocol?
  private var playbackEndObserver: NSObjectProtocol?
  private var timeObserverToken: Any?
  private var playbackTimeObserverToken: Any?
  private var subtitleTimeObserverToken: Any?
  private(set) var isTornDown = false

  init(notificationCenter: NotificationCenter, periodicTimeInterval: TimeInterval = 10) {
    self.notificationCenter = notificationCenter
    self.player = AVPlayer()
    player.appliesMediaSelectionCriteriaAutomatically = false
    player.automaticallyWaitsToMinimizeStalling = true

    rateObservation = player.observe(\.rate, options: [.new]) { [weak self] player, _ in
      Task { @MainActor in self?.onRateChange?(player.rate) }
    }
    timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
      Task { @MainActor in self?.onTimeControlStatusChange?(player.timeControlStatus) }
    }
    let interval = CMTime(seconds: periodicTimeInterval, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
    timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
      guard time.seconds > 60 else { return }
      Task { @MainActor in self?.onPeriodicTime?(time.seconds) }
    }
    let chromeInterval = CMTime(seconds: 0.25, preferredTimescale: 600)
    playbackTimeObserverToken = player.addPeriodicTimeObserver(
      forInterval: chromeInterval, queue: .main
    ) { [weak self] time in
      let duration = self?.player.currentItem?.duration.seconds ?? 0
      Task { @MainActor in self?.onPlaybackTime?(time.seconds, duration) }
    }
    let subtitleInterval = CMTime(seconds: 0.05, preferredTimescale: 600)
    subtitleTimeObserverToken = player.addPeriodicTimeObserver(
      forInterval: subtitleInterval, queue: .main
    ) { [weak self] time in
      self?.onSubtitleTime?(time.seconds)
    }
  }

  func replaceCurrentItem(
    url: URL,
    maximumResolution: CGSize?
  ) -> AVPlayerItem {
    removeItemObservers()
    // External subtitles (Anime365 VTT) are rendered by the player's own cue overlay; no
    // AVComposition is needed, which keeps remote playback free of synchronous track loading.
    let item = AVPlayerItem(url: url)
    item.preferredMaximumResolution = maximumResolution ?? .zero
    player.replaceCurrentItem(with: item)

    statusObservation = item.observe(\.status, options: [.new, .initial]) { [weak self, weak item] observed, _ in
      guard let self, let item, self.player.currentItem === item else { return }
      Task { @MainActor in
        switch observed.status {
        case .readyToPlay: self.onItemReady?(item)
        case .failed: self.onItemFailure?(item)
        default: break
        }
      }
    }
    mediaSelectionObserver = notificationCenter.addObserver(
      forName: AVPlayerItem.mediaSelectionDidChangeNotification,
      object: item,
      queue: .main
    ) { [weak self, weak item] _ in
      Task { @MainActor in
        guard let self, let item, self.player.currentItem === item else { return }
        self.onMediaSelectionChange?(item)
      }
    }
    playbackEndObserver = notificationCenter.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime,
      object: item,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.onItemFinished?() }
    }
    return item
  }

  func detachCurrentItem() {
    removeItemObservers()
    player.replaceCurrentItem(with: nil)
  }

  func teardown() {
    guard !isTornDown else { return }
    isTornDown = true
    removeItemObservers()
    rateObservation?.invalidate()
    timeControlObservation?.invalidate()
    rateObservation = nil
    timeControlObservation = nil
    if let timeObserverToken {
      player.removeTimeObserver(timeObserverToken)
      self.timeObserverToken = nil
    }
    if let playbackTimeObserverToken {
      player.removeTimeObserver(playbackTimeObserverToken)
      self.playbackTimeObserverToken = nil
    }
    if let subtitleTimeObserverToken {
      player.removeTimeObserver(subtitleTimeObserverToken)
      self.subtitleTimeObserverToken = nil
    }
    player.pause()
    player.replaceCurrentItem(with: nil)
  }

  deinit {
    MainActor.assumeIsolated { teardown() }
  }

  private func removeItemObservers() {
    statusObservation?.invalidate()
    statusObservation = nil
    if let mediaSelectionObserver {
      notificationCenter.removeObserver(mediaSelectionObserver)
      self.mediaSelectionObserver = nil
    }
    if let playbackEndObserver {
      notificationCenter.removeObserver(playbackEndObserver)
      self.playbackEndObserver = nil
    }
  }

}
