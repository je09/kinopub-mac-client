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

  private let notificationCenter: NotificationCenter
  private var rateObservation: NSKeyValueObservation?
  private var timeControlObservation: NSKeyValueObservation?
  private var statusObservation: NSKeyValueObservation?
  private var mediaSelectionObserver: NSObjectProtocol?
  private var playbackEndObserver: NSObjectProtocol?
  private var timeObserverToken: Any?
  private var playbackTimeObserverToken: Any?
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
  }

  func replaceCurrentItem(
    url: URL,
    maximumResolution: CGSize?,
    videoComposition: AVVideoComposition? = nil,
    subtitleURL: URL? = nil
  ) -> AVPlayerItem {
    removeItemObservers()
    let item: AVPlayerItem
    if let subtitleURL {
      // Attach the external WebVTT file as a text track so the existing legible-selection UI
      // (subtitle menu + overlay) works unchanged.
      item = Self.makeItemWithSubtitles(videoURL: url, subtitleURL: subtitleURL)
      item.videoComposition = videoComposition
    } else {
      item = AVPlayerItem(url: url)
    }
    item.preferredMaximumResolution = maximumResolution ?? .zero
    item.videoComposition = videoComposition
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

  /// Builds an AVComposition combining the video/audio with a WebVTT subtitle track, so external
  /// subtitles surface through the standard legible media selection (the subtitle menu).
  private static func makeItemWithSubtitles(videoURL: URL, subtitleURL: URL) -> AVPlayerItem {
    let composition = AVMutableComposition()
    let videoAsset = AVURLAsset(url: videoURL)
    if let track = videoAsset.tracks(withMediaType: .video).first,
       let target = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
      try? target.insertTimeRange(track.timeRange, of: track, at: .zero)
    }
    if let track = videoAsset.tracks(withMediaType: .audio).first,
       let target = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
      try? target.insertTimeRange(track.timeRange, of: track, at: .zero)
    }
    let subtitleAsset = AVURLAsset(url: subtitleURL)
    if let track = subtitleAsset.tracks(withMediaType: .text).first,
       let target = composition.addMutableTrack(withMediaType: .text, preferredTrackID: kCMPersistentTrackID_Invalid) {
      try? target.insertTimeRange(track.timeRange, of: track, at: .zero)
    }
    return AVPlayerItem(asset: composition)
  }
}
