import AVFoundation
import Combine
import Foundation
import KinoPubBackend
import KinoPubKit
import KinoPubLogging
import OSLog
import SwiftUI

struct PlayerMediaOption: Identifiable, Equatable {
  let id: Int
  let title: String
}

@MainActor
final class PlayerManager: ObservableObject {
  @Published private(set) var playbackState: PlaybackState = .preparing
  @Published private(set) var isPlaying = false
  @Published private(set) var currentTime: TimeInterval = 0
  @Published private(set) var duration: TimeInterval = 0
  @Published var volume: Float = 1 {
    didSet { player.volume = volume }
  }
  @Published var isMuted = false {
    didSet { player.isMuted = isMuted }
  }
  private var continueTime: TimeInterval?
  @Published var playbackError: String?
  @Published private(set) var playbackErrorTitle = "Playback failed"
  @Published private(set) var hasNextEpisode = false
  @Published private(set) var hasPreviousEpisode = false
  @Published private(set) var shouldReturnToContent = false
  @Published private(set) var streamQuality: StreamQuality
  @Published var threeDMode: ThreeDMode = .off
  @Published private(set) var audioOptions: [PlayerMediaOption] = []
  @Published private(set) var subtitleOptions: [PlayerMediaOption] = []
  @Published private(set) var selectedAudioID: Int?
  @Published private(set) var selectedSubtitleID: Int?

  var player: AVPlayer { playerController.player }
  var playerTitle: String { playItem.playerTitle }
  var playerSubtitle: String? { playItem.playerSubtitle }
  var is3D: Bool {
    FeatureFlags.threeDEnabled && (playItem as? MediaItem)?.type.lowercased() == "3d"
  }
  var offersStreamQualitySelection: Bool {
    guard watchMode == .media, !is3D, currentSource?.isRemoteMedia == true else { return false }
    if case .remote(_, .http) = currentSource { return false }
    return true
  }
  var maximumStreamResolution: Int? {
    let resolution = playItem.files.map { max($0.resolution, $0.h) }.max() ?? 0
    return resolution > 0 ? resolution : nil
  }

  private var playItem: any PlayableItem
  private let watchMode: WatchMode
  private let localProgressStore: LocalWatchProgressStore
  private let libraryState: LibraryViewState
  private let mediaPreferences: MediaPreferenceStore
  private let playbackActivity: any PlaybackActivityCoordinating
  private let remoteCommands: any PlayerRemoteCommandManaging
  private let episodeQueue: [Episode]
  private let session = PlaybackSession()
  private let sourceRepository: PlaybackSourceRepository
  private let watchProgressSync: WatchProgressSync
  private let playerController: AVPlayerController
  private var currentSource: ResolvedPlaybackSource?
  private var seekObservation: NSKeyValueObservation?
  private var subtitleRestoreTask: Task<Void, Never>?
  private var sourceTask: Task<Void, Never>?
  private var pendingWatchMarks: [WatchProgressMark] = []
  private var watchMarkSubmission: Task<Void, Never>?
  private var didHandlePlaybackEnd = false
  private var didStop = false

  init(
    playItem: any PlayableItem,
    watchMode: WatchMode,
    downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>,
    actionsService: UserActionsService,
    contentService: VideoContentService,
    localProgressStore: LocalWatchProgressStore,
    libraryState: LibraryViewState,
    preferences: any UserPreferences,
    fileMetadata: any FileMetadataReading,
    playbackActivity: any PlaybackActivityCoordinating,
    remoteCommands: any PlayerRemoteCommandManaging,
    notificationCenter: NotificationCenter,
    episodeQueue: [Episode] = []
  ) {
    self.playItem = playItem
    self.watchMode = watchMode
    self.localProgressStore = localProgressStore
    self.libraryState = libraryState
    self.mediaPreferences = MediaPreferenceStore(preferences: preferences, libraryState: libraryState)
    self.playbackActivity = playbackActivity
    self.remoteCommands = remoteCommands
    self.episodeQueue = episodeQueue
    self.sourceRepository = PlaybackSourceRepository(
      downloadedFilesDatabase: downloadedFilesDatabase,
      remote: VideoContentPlaybackSourceRemote(contentService: contentService),
      fileMetadata: fileMetadata)
    self.watchProgressSync = WatchProgressSync(actionsService: actionsService)
    self.playerController = AVPlayerController(notificationCenter: notificationCenter)
    self.streamQuality = preferences.streamQuality

    playbackActivity.beginExclusivePlayback()
    if watchMode == .media, is3D {
      threeDMode = preferences.threeDMode
    }
    seedContinueTime()
    bindPlayerController()
    updateEpisodeNavigation()
    configureRemoteCommands()
  }

  deinit {
    sourceTask?.cancel()
    watchMarkSubmission?.cancel()
    subtitleRestoreTask?.cancel()
    MainActor.assumeIsolated {
      playerController.teardown()
      remoteCommands.teardown()
      playbackActivity.endExclusivePlayback()
    }
    let progressSync = watchProgressSync
    Task { await progressSync.shutdown() }
  }

  func startPlayback() async {
    didStop = false
    shouldReturnToContent = false
    sourceTask?.cancel()
    sourceTask = nil
    await prepareCurrentItem(autoplay: true)
    await fetchWatchMark()
    seekToContinueWatching()
  }

  func togglePlayback() {
    isPlaying ? player.pause() : player.play()
  }

  func seek(by offset: TimeInterval) {
    seek(to: currentTime + offset)
  }

  func seek(to seconds: TimeInterval) {
    let upper = duration > 0 ? max(duration - 0.05, 0) : .greatestFiniteMagnitude
    let target = min(max(seconds, 0), upper)
    player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                toleranceBefore: .zero, toleranceAfter: .zero)
    currentTime = target
  }

  func selectAudio(_ id: Int) {
    guard let item = player.currentItem else { return }
    Task {
      guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible),
            group.options.indices.contains(id)
      else { return }
      item.select(group.options[id], in: group)
      selectedAudioID = id
      await mediaPreferences.captureSelection(from: item, itemID: playItem.metadata.contentID)
    }
  }

  func selectSubtitle(_ id: Int?) {
    guard let item = player.currentItem else { return }
    Task {
      guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
      let option = id.flatMap { group.options.indices.contains($0) ? group.options[$0] : nil }
      item.select(option, in: group)
      selectedSubtitleID = id
      await mediaPreferences.captureSelection(from: item, itemID: playItem.metadata.contentID)
    }
  }

  func playNextEpisode() {
    playAdjacentEpisode(offset: 1)
  }

  func playPreviousEpisode() {
    playAdjacentEpisode(offset: -1)
  }

  func setStreamQuality(_ quality: StreamQuality) {
    streamQuality = quality
    mediaPreferences.setStreamQuality(quality)
    player.currentItem?.preferredMaximumResolution = quality.maxResolution ?? .zero
  }

  func stopPlayback() {
    guard !didStop else { return }
    didStop = true
    sourceTask?.cancel()
    subtitleRestoreTask?.cancel()
    seekObservation?.invalidate()
    seekObservation = nil
    player.pause()
    playerController.teardown()
    remoteCommands.teardown()
    playbackActivity.endExclusivePlayback()
    Task { await watchProgressSync.shutdown() }
  }

  func saveWatchMark(time: TimeInterval) {
    if watchMode == .media {
      let duration = player.currentItem?.duration.seconds ?? 0
      localProgressStore.recordProgress(
        mediaId: playItem.metadata.id,
        position: time,
        duration: duration,
        season: playItem.metadata.season,
        episode: playItem.metadata.video)
    }
    submitWatchMark(time: Int(time))
  }

  func fetchWatchMark() async {
    guard watchMode == .media else { return }
    var remoteTime: TimeInterval = 0
    do {
      let metadata = playItem.metadata
      let mark = try await watchProgressSync.fetch(
        id: metadata.id,
        video: metadata.video,
        season: metadata.season)
      remoteTime = mark.item.videos?.first?.time
        ?? mark.item.seasons?.first?.episodes.first?.time
        ?? 0
    } catch is CancellationError {
      return
    } catch {
      Logger.app.error("Failed to fetch watch mark: \(error)")
    }

    let localTime = localProgressStore.entry(
      forId: playItem.metadata.id,
      season: playItem.metadata.season,
      episode: playItem.metadata.video)?.position ?? 0
    continueTime = PlaybackResumePosition.best(remote: remoteTime, local: localTime)
  }

  func seekToContinueWatching() {
    guard let continueTime else { return }
    self.continueTime = nil
    seekToResume(continueTime)
  }

  private func seekToResume(_ position: TimeInterval) {
    let time = CMTime(seconds: effectiveResumeTime(position), preferredTimescale: CMTimeScale(NSEC_PER_SEC))
    if player.currentItem?.status == .readyToPlay {
      player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
      return
    }
    seekObservation = player.currentItem?.observe(\.status, options: [.new]) { [weak self] item, _ in
      guard item.status == .readyToPlay else { return }
      Task { @MainActor in
        guard let self, self.player.currentItem === item else { return }
        let time = CMTime(
          seconds: self.effectiveResumeTime(position),
          preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        self.player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        self.seekObservation?.invalidate()
        self.seekObservation = nil
      }
    }
  }

  /// A watched-to-end entry would seek to the credits and immediately finish, auto-advancing to the
  /// next episode. Restart from the beginning instead when the resume point is past 90%.
  private func effectiveResumeTime(_ position: TimeInterval) -> TimeInterval {
    let duration = player.currentItem?.duration.seconds ?? 0
    guard duration.isFinite, duration > 0, position >= duration * 0.9 else { return position }
    return 0
  }

  func setThreeDMode(_ mode: ThreeDMode) {
    threeDMode = mode
    mediaPreferences.setThreeDMode(mode)
    guard let item = player.currentItem else { return }
    item.videoComposition = ThreeDVideoComposition.make(for: item.asset, mode: mode)
  }

  private func bindPlayerController() {
    playerController.onRateChange = { [weak self] rate in
      guard let self else { return }
      self.isPlaying = rate > 0
      Task { await self.updateStateAfterRateChange(rate) }
    }
    playerController.onTimeControlStatusChange = { [weak self] status in
      guard status == .waitingToPlayAtSpecifiedRate, let self else { return }
      Task {
        await self.session.buffering()
        await self.publishCurrentState()
      }
    }
    playerController.onItemReady = { [weak self] item in
      guard let self else { return }
      Task { await self.itemBecameReady(item) }
    }
    playerController.onItemFailure = { [weak self] item in
      self?.handlePlaybackFailure(item)
    }
    playerController.onItemFinished = { [weak self] in
      self?.playbackDidFinish()
    }
    playerController.onMediaSelectionChange = { [weak self] item in
      guard let self, self.player.currentItem === item else { return }
      Task { await self.captureCurrentMediaSelection() }
    }
    playerController.onPeriodicTime = { [weak self] time in
      self?.saveWatchMark(time: time)
      Task { await self?.captureCurrentMediaSelection() }
    }
    playerController.onPlaybackTime = { [weak self] current, duration in
      guard let self else { return }
      self.currentTime = current.isFinite ? max(current, 0) : 0
      self.duration = duration.isFinite ? max(duration, 0) : 0
    }
  }

  private func prepareCurrentItem(autoplay: Bool) async {
    await session.prepare()
    await publishCurrentState()
    let descriptor = sourceDescriptor
    do {
      var source = try await sourceRepository.resolveInitialSource(for: descriptor, mode: watchMode)
      if !(await sourceRepository.sourceStillExists(source)) {
        source = try await sourceRepository.resolveInitialSource(for: descriptor, mode: watchMode)
      }
      try Task.checkCancellation()
      currentSource = source
      install(source: source)
      if autoplay { player.play() }
    } catch is CancellationError {
      return
    } catch {
      presentFailure(error.localizedDescription)
      await session.fail(error.localizedDescription)
      await publishCurrentState()
    }
  }

  private func install(source: ResolvedPlaybackSource) {
    let composition: AVVideoComposition?
    if is3D, threeDMode != .off {
      let asset = AVURLAsset(url: source.url)
      composition = ThreeDVideoComposition.make(for: asset, mode: threeDMode)
    } else {
      composition = nil
    }
    didHandlePlaybackEnd = false
    _ = playerController.replaceCurrentItem(
      url: source.url,
      maximumResolution: watchMode == .media ? streamQuality.maxResolution : nil,
      videoComposition: composition)
  }

  private func handlePlaybackFailure(_ item: AVPlayerItem) {
    guard player.currentItem === item else { return }
    guard watchMode == .media,
          currentSource?.isRemoteMedia == true,
          PlaybackFailureDiagnostics.isForbidden(item)
    else {
      let message = PlaybackFailureDiagnostics.message(for: item)
      presentFailure(message)
      Task {
        await self.session.fail(message)
        await self.publishCurrentState()
      }
      return
    }
    sourceTask?.cancel()
    sourceTask = Task { [weak self, weak item] in
      guard let self, let item else { return }
      await self.recoverPlayback(after: item)
    }
  }

  private func recoverPlayback(after failedItem: AVPlayerItem) async {
    let resumeTime = failedItem.currentTime()
    player.pause()
    playerController.detachCurrentItem()
    var lastError: Error?
    while let recoverySource = await session.beginRecovery() {
      await publishCurrentState()
      do {
        let source = try await sourceRepository.refreshedSource(
          for: sourceDescriptor,
          source: recoverySource,
          maximumResolution: streamQuality.maxResolution.map { Int($0.height) })
        try Task.checkCancellation()
        currentSource = source
        install(source: source)
        if resumeTime.isNumeric, resumeTime.seconds > 0 {
          await player.seek(to: resumeTime, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        await session.recoverySucceeded()
        await publishCurrentState()
        playbackError = nil
        player.play()
        return
      } catch is CancellationError {
        return
      } catch {
        lastError = error
      }
    }
    let message = lastError?.localizedDescription ?? "Could not obtain an accessible playback URL."
    presentFailure(message)
    await session.fail(message)
    await publishCurrentState()
  }

  private func itemBecameReady(_ item: AVPlayerItem) async {
    guard player.currentItem === item else { return }
    await session.becameReady()
    await publishCurrentState()
    guard watchMode == .media else { return }
    await mediaPreferences.applyPreferredAudio(to: item, itemID: playItem.metadata.contentID)
    subtitleRestoreTask?.cancel()
    subtitleRestoreTask = await mediaPreferences.restorePreferredSubtitle(
      to: item,
      itemID: playItem.metadata.contentID)
    await publishMediaOptions(for: item)
  }

  private func publishMediaOptions(for item: AVPlayerItem) async {
    if let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) {
      audioOptions = group.options.enumerated().map {
        PlayerMediaOption(id: $0.offset, title: $0.element.displayName)
      }
      selectedAudioID = item.currentMediaSelection.selectedMediaOption(in: group)
        .flatMap { group.options.firstIndex(of: $0) }
    } else {
      audioOptions = []
      selectedAudioID = nil
    }

    if let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) {
      subtitleOptions = group.options.enumerated().map {
        PlayerMediaOption(id: $0.offset, title: $0.element.displayName)
      }
      selectedSubtitleID = item.currentMediaSelection.selectedMediaOption(in: group)
        .flatMap { group.options.firstIndex(of: $0) }
    } else {
      subtitleOptions = []
      selectedSubtitleID = nil
    }
  }

  private func updateStateAfterRateChange(_ rate: Float) async {
    await session.rateChanged(rate)
    await publishCurrentState()
  }

  private func publishCurrentState() async {
    playbackState = await session.snapshot()
  }

  private func playbackDidFinish() {
    guard !didHandlePlaybackEnd else { return }
    didHandlePlaybackEnd = true
    markFinished()
    Task {
      await self.session.finish()
      await self.publishCurrentState()
    }
    guard playAdjacentEpisode(offset: 1) else {
      player.pause()
      shouldReturnToContent = true
      return
    }
  }

  @discardableResult
  private func playAdjacentEpisode(offset: Int) -> Bool {
    guard let current = playItem as? Episode,
          let episode = PlaybackQueueNavigator(items: episodeQueue)
            .adjacent(to: current.id, offset: offset)
    else { return false }
    player.pause()
    playItem = episode
    continueTime = nil
    seedContinueTime()
    updateEpisodeNavigation()
    sourceTask?.cancel()
    sourceTask = Task { [weak self] in
      guard let self, !Task.isCancelled else { return }
      await self.prepareCurrentItem(autoplay: true)
    }
    return true
  }

  private func updateEpisodeNavigation() {
    guard let current = playItem as? Episode else {
      hasPreviousEpisode = false
      hasNextEpisode = false
      remoteCommands.update(hasPrevious: false, hasNext: false)
      return
    }
    let availability = PlaybackQueueNavigator(items: episodeQueue).availability(for: current.id)
    hasPreviousEpisode = availability.previous
    hasNextEpisode = availability.next
    remoteCommands.update(hasPrevious: hasPreviousEpisode, hasNext: hasNextEpisode)
  }

  private func configureRemoteCommands() {
    guard !episodeQueue.isEmpty else { return }
    remoteCommands.configure(
      onPrevious: { [weak self] in self?.playPreviousEpisode() },
      onNext: { [weak self] in self?.playNextEpisode() })
  }

  private func seedContinueTime() {
    guard watchMode == .media,
          let entry = localProgressStore.entry(
            forId: playItem.metadata.id,
            season: playItem.metadata.season,
            episode: playItem.metadata.video),
          entry.position > 0
    else { return }
    continueTime = entry.position
  }

  private func submitWatchMark(time: Int) {
    let metadata = playItem.metadata
    let mark = WatchProgressMark(
      id: metadata.id,
      video: metadata.video,
      season: metadata.season,
      time: time)
    if let index = pendingWatchMarks.lastIndex(where: { $0.identity == mark.identity }) {
      let pending = pendingWatchMarks[index]
      pendingWatchMarks[index] = WatchProgressMark(
        id: pending.id,
        video: pending.video,
        season: pending.season,
        time: max(pending.time, mark.time))
    } else {
      pendingWatchMarks.append(mark)
    }
    guard watchMarkSubmission == nil else { return }
    watchMarkSubmission = Task { [weak self] in
      await Task.yield()
      guard let self else { return }
      while !Task.isCancelled, !self.pendingWatchMarks.isEmpty {
        let next = self.pendingWatchMarks.removeFirst()
        await self.watchProgressSync.enqueue(next)
      }
      self.watchMarkSubmission = nil
    }
  }

  private func markFinished() {
    guard watchMode == .media else { return }
    let duration = player.currentItem?.duration.seconds ?? 0
    guard duration.isFinite, duration > 0 else { return }
    localProgressStore.clear(id: playItem.metadata.id)
    libraryState.recordPlaybackFinished(
      itemId: playItem.metadata.id,
      episodeId: (playItem as? Episode)?.id)
    submitWatchMark(time: Int(duration))
  }

  private var sourceDescriptor: PlaybackSourceDescriptor {
    PlaybackSourceDescriptor(
      contentID: playItem.metadata.contentID,
      mediaID: (playItem as? MediaItem)?.videos?.first?.id ?? playItem.id,
      files: playItem.files,
      trailerURL: playItem.trailer?.url,
      isThreeDimensional: is3D)
  }

  private func presentFailure(_ message: String) {
    playbackErrorTitle = "Playback failed"
    playbackError = message
    Logger.app.error("Playback failed: \(message)")
  }

  private func captureCurrentMediaSelection() async {
    guard watchMode == .media, let item = player.currentItem else { return }
    await mediaPreferences.captureSelection(from: item, itemID: playItem.metadata.contentID)
  }
}
