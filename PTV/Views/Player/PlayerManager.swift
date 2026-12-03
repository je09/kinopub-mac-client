import AVFoundation
import Combine
import Foundation
import PTVDomain
import PTVKit
import PTVLogging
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
  @Published private(set) var audioOptions: [PlayerMediaOption] = []
  @Published private(set) var subtitleOptions: [PlayerMediaOption] = []
  @Published private(set) var selectedAudioID: Int?
  @Published private(set) var selectedSubtitleID: Int?
  /// Parsed external subtitle cues (Anime365 .vtt, a chosen kino.pub .srt). Rendered by the
  /// player's own overlay.
  @Published private(set) var externalSubtitleCues: [SubtitleCue] = []
  @Published private(set) var externalSubtitlesEnabled = false
  @Published private(set) var activeExternalSubtitleCue: String?
  /// The item's sideloadable subtitle files (kino.pub ships one per language); each becomes a
  /// subtitle-menu entry, loaded only when picked.
  @Published private(set) var externalSubtitleTracks: [PlaybackSubtitleTrack] = []
  @Published private(set) var selectedExternalSubtitleTrackID: String?
  /// Provider translation options (Anime365 renditions); the subtitled ones drive the subtitle menu.
  @Published private(set) var translationOptions: [ProviderTranslationOption] = []
  @Published private(set) var selectedTranslationID: TranslationID?

  var player: AVPlayer { playerController.player }
  var playerTitle: String { playItem.title }
  var playerSubtitle: String? { playItem.subtitle }

  /// Whether an external (provider VTT) subtitle track is available for this item.
  var externalSubtitleAvailable: Bool { !externalSubtitleCues.isEmpty }

  func setExternalSubtitlesEnabled(_ enabled: Bool) {
    externalSubtitlesEnabled = enabled
    if enabled { selectedSubtitleID = nil }
    if !enabled { selectedExternalSubtitleTrackID = nil }
    updateActiveExternalSubtitleCue(at: currentTime)
  }

  /// Loads (or clears) one of the item's external subtitle files. The bytes are fetched on demand:
  /// most playbacks never open the menu, and the signed link is short-lived anyway.
  func selectExternalSubtitleTrack(_ id: String?) {
    externalSubtitleTask?.cancel()
    guard let id, let track = externalSubtitleTracks.first(where: { $0.id == id }) else {
      selectedExternalSubtitleTrackID = nil
      externalSubtitleCues = []
      externalSubtitlesEnabled = false
      activeExternalSubtitleCue = nil
      return
    }
    selectedExternalSubtitleTrackID = id
    // The AVPlayer-owned track and the overlay would otherwise render on top of each other.
    selectSubtitle(nil)
    let descriptor = currentDescriptor ?? sourceDescriptor
    externalSubtitleTask = Task { [weak self] in
      guard let self,
            let data = await self.sourceRepository.externalSubtitleData(for: track, in: descriptor)
      else { return }
      let cues = SubtitleCueParser.parse(data, shift: track.shift)
      guard !Task.isCancelled else { return }
      Logger.app.debug("subtitle: parsed \(cues.count) cues for track \(track.id)")
      self.externalSubtitleCues = cues
      self.externalSubtitlesEnabled = !cues.isEmpty
      self.updateActiveExternalSubtitleCue(at: self.currentTime)
      if cues.isEmpty { self.selectedExternalSubtitleTrackID = nil }
    }
  }
  var offersStreamQualitySelection: Bool {
    guard watchMode == .media, currentSource?.isRemoteMedia == true else { return false }
    if case .remote(let source) = currentSource, source.recovery == .http { return false }
    return true
  }
  private var playItem: PlaybackItem
  private let watchMode: WatchMode
  private let localProgressStore: LocalWatchProgressStore
  private let libraryState: LibraryViewState
  private let mediaPreferences: MediaPreferenceStore
  private let playbackActivity: any PlaybackActivityCoordinating
  private let remoteCommands: any PlayerRemoteCommandManaging
  private let episodeQueue: [PlaybackItem]
  private let session = PlaybackSession()
  private let sourceRepository: PlaybackSourceRepository
  private let watchProgressSync: WatchProgressSync
  private let playerController: AVPlayerController
  private var currentSource: ResolvedPlaybackSource?
  private var currentDescriptor: PlaybackSourceDescriptor?
  private var seekObservation: NSKeyValueObservation?
  private var subtitleRestoreTask: Task<Void, Never>?
  private var sourceTask: Task<Void, Never>?
  private var translationSelectionTask: Task<Void, Never>?
  private var audioSelectionTask: Task<Void, Never>?
  private var subtitleSelectionTask: Task<Void, Never>?
  private var installedTranslationID: TranslationID?
  private var pendingWatchMarks: [WatchProgressMark] = []
  private var watchMarkSubmission: Task<Void, Never>?
  private var didHandlePlaybackEnd = false
  private var didStop = false

  init(
    playItem: PlaybackItem,
    watchMode: WatchMode,
    downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>,
    actionsService: UserActionsService,
    watchProgressSync: WatchProgressSync,
    contentService: VideoContentService,
    localProgressStore: LocalWatchProgressStore,
    libraryState: LibraryViewState,
    preferences: any UserPreferences,
    fileMetadata: any FileMetadataReading,
    playbackActivity: any PlaybackActivityCoordinating,
    remoteCommands: any PlayerRemoteCommandManaging,
    notificationCenter: NotificationCenter,
    playbackRepository: (any PlaybackRepository)? = nil,
    episodeQueue: [PlaybackItem] = []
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
      fileMetadata: fileMetadata,
      playbackRepository: playbackRepository,
      subtitleMaterializer: SystemSubtitleFileMaterializer())
    self.watchProgressSync = watchProgressSync
    self.playerController = AVPlayerController(notificationCenter: notificationCenter)
    self.streamQuality = preferences.streamQuality

    playbackActivity.beginExclusivePlayback()
    seedContinueTime()
    bindPlayerController()
    updateEpisodeNavigation()
    configureRemoteCommands()
    // Lets AppKit surfaces outside the SwiftUI tree (the Dock menu) drive this playback.
    DockPlaybackCenter.shared.register(self)
  }

  deinit {
    sourceTask?.cancel()
    translationSelectionTask?.cancel()
    audioSelectionTask?.cancel()
    subtitleSelectionTask?.cancel()
    watchMarkSubmission?.cancel()
    subtitleRestoreTask?.cancel()
    MainActor.assumeIsolated {
      DockPlaybackCenter.shared.unregister(self)
      playerController.teardown()
      remoteCommands.teardown()
      playbackActivity.endExclusivePlayback()
      subtitleTask?.cancel()
    }
    let progressSync = watchProgressSync
    Task { await progressSync.shutdown() }
  }

  func startPlayback() async {
    didStop = false
    shouldReturnToContent = false
    playbackError = nil
    DockPlaybackCenter.shared.register(self)
    // The resume-store guard drops first-time writes for unregistered ids; the player registers
    // its own item so a direct play (without the details model) still records progress.
    localProgressStore.register(playItem.contentID)
    sourceTask?.cancel()
    sourceTask = nil
    await prepareCurrentItem(autoplay: true)
    await fetchWatchMark()
    seekToContinueWatching()
  }

  func togglePlayback() {
    if playbackError != nil {
      retryPlayback()
      return
    }
    isPlaying ? player.pause() : player.play()
  }

  /// A playback failure (kino.pub's 403 rate limit among them) leaves the player window open; the
  /// play button retries from inside the player: fresh source resolution, resume from local
  /// progress — no re-clicking the episode in the media view.
  func retryPlayback() {
    guard playbackError != nil else { return }
    Task { await startPlayback() }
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
    publishNowPlaying()
  }

  func selectAudio(_ id: Int) {
    guard let item = player.currentItem else { return }
    selectedAudioID = id
    audioSelectionTask?.cancel()
    audioSelectionTask = Task { [weak self, weak item] in
      guard let self, let item,
            let group = try? await item.asset.loadMediaSelectionGroup(for: .audible),
            !Task.isCancelled,
            self.player.currentItem === item,
            self.selectedAudioID == id,
            group.options.indices.contains(id)
      else { return }
      item.select(group.options[id], in: group)
      await self.mediaPreferences.captureSelection(from: item, itemID: self.playItem.contentID)
    }
  }

  func selectSubtitle(_ id: Int?) {
    guard let item = player.currentItem else { return }
    selectedSubtitleID = id
    subtitleSelectionTask?.cancel()
    subtitleSelectionTask = Task { [weak self, weak item] in
      guard let self, let item,
            let group = try? await item.asset.loadMediaSelectionGroup(for: .legible),
            !Task.isCancelled,
            self.player.currentItem === item,
            self.selectedSubtitleID == id
      else { return }
      let option = id.flatMap { group.options.indices.contains($0) ? group.options[$0] : nil }
      item.select(option, in: group)
      await self.mediaPreferences.captureSelection(from: item, itemID: self.playItem.contentID)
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
    DockPlaybackCenter.shared.unregister(self)
    sourceTask?.cancel()
    translationSelectionTask?.cancel()
    audioSelectionTask?.cancel()
    subtitleSelectionTask?.cancel()
    subtitleRestoreTask?.cancel()
    externalSubtitleTask?.cancel()
    externalSubtitleListTask?.cancel()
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
        contentID: playItem.contentID,
        position: time,
        duration: duration,
        season: playItem.seasonNumber,
        episode: playItem.episodeNumber)
    }
    submitWatchMark(time: Int(time))
  }

  func fetchWatchMark() async {
    guard watchMode == .media else { return }
    var remoteTime: TimeInterval = 0
    // Anime365 has no server watch-mark endpoint: resumes are local-only.
    guard watchProgressSync.canSyncResume(for: playItem.contentID) else {
      let localTime = localProgressStore.entry(
        for: playItem.contentID,
        season: playItem.seasonNumber,
        episode: playItem.episodeNumber)?.position ?? 0
      continueTime = PlaybackResumePosition.best(remote: 0, local: localTime)
      return
    }
    do {
      let mark = try await watchProgressSync.fetchResumeTime(
        id: playItem.contentID.integerValue ?? 0,
        video: playItem.episodeNumber,
        season: playItem.seasonNumber)
      remoteTime = TimeInterval(mark)
    } catch is CancellationError {
      return
    } catch {
      Logger.app.error("Failed to fetch watch mark: \(error)")
    }

    let localTime = localProgressStore.entry(
      for: playItem.contentID,
      season: playItem.seasonNumber,
      episode: playItem.episodeNumber)?.position ?? 0
    continueTime = PlaybackResumePosition.best(remote: remoteTime, local: localTime)
  }

  func seekToContinueWatching() {
    guard let continueTime else { return }
    self.continueTime = nil
    seekToResume(continueTime)
  }

  private func seekToResume(_ position: TimeInterval) {
    seekObservation?.invalidate()
    seekObservation = nil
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

  private func bindPlayerController() {
    playerController.onRateChange = { [weak self] rate in
      guard let self else { return }
      self.isPlaying = rate > 0
      self.publishNowPlaying()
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
      let duration = duration.isFinite ? max(duration, 0) : 0
      guard duration != self.duration else { return }
      self.duration = duration
      self.publishNowPlaying()
    }
    playerController.onSubtitleTime = { [weak self] time in
      self?.updateActiveExternalSubtitleCue(at: time)
    }
  }

  private func updateActiveExternalSubtitleCue(at time: TimeInterval) {
    guard externalSubtitlesEnabled, !externalSubtitleCues.isEmpty else {
      if activeExternalSubtitleCue != nil { activeExternalSubtitleCue = nil }
      return
    }

    let text = SubtitleCueLookup.text(in: externalSubtitleCues, at: time)
    if activeExternalSubtitleCue != text { activeExternalSubtitleCue = text }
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
      currentDescriptor = descriptor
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

  /// Loads the provider translation list once per item; the subtitled renditions become the
  /// subtitle menu options. The played default (adapter's preferred translation) is checked.
  private func loadTranslationOptions(source: ResolvedPlaybackSource) {
    let contentID = playItem.contentID
    let episodeID = playItem.episodeID
    Task { [weak self] in
      let options = await self?.sourceRepository.availableTranslations(for: contentID, episode: episodeID) ?? []
      guard let self else { return }
      self.translationOptions = options
      if self.selectedTranslationID == nil {
        let defaultID = Self.defaultTranslationID(in: options)
        self.selectedTranslationID = defaultID
        self.installedTranslationID = defaultID
      }
    }
  }

  private static func defaultTranslationID(in options: [ProviderTranslationOption]) -> TranslationID? {
    if let subtitledRu = options.first(where: { $0.kind == .subtitles && $0.typeLang == "ru" }) {
      return subtitledRu.id
    }
    if let subtitled = options.first(where: { $0.kind == .subtitles }) { return subtitled.id }
    return options.first?.id
  }

  /// Distinct audio choices from the provider translations: the original plus one entry per
  /// dubbing rendition. Subtitled renditions share the original audio.
  var audioTranslationChoices: [(id: TranslationID, title: String)] {
    var seenKinds = Set<String>()
    var choices: [(TranslationID, String)] = []
    for option in translationOptions {
      let key: String
      let title: String
      switch option.kind {
      case .original:
        key = "original"
        title = option.displayTitle ?? "Оригинал"
      case .dubbing:
        key = "dubbing:" + (option.typeLang ?? "")
        title = option.displayTitle ?? "Озвучка"
      case .subtitles:
        continue // subtitled renditions keep the original audio; covered by "original"
      }
      guard !seenKinds.contains(key) else { continue }
      seenKinds.insert(key)
      choices.append((option.id, title))
    }
    return choices
  }

  /// Whether the playing rendition belongs to an audio choice (for the menu checkmark).
  var selectedAudioTranslationID: TranslationID? {
    guard let selected = selectedTranslationID,
          let option = translationOptions.first(where: { $0.id == selected })
    else { return nil }
    if option.kind == .subtitles {
      // Subtitled renditions count as the original audio.
      return translationOptions.first(where: { $0.kind == .original })?.id ?? selected
    }
    return selected
  }

  /// Re-resolves the source with a chosen translation (new stream + its subtitles), keeping the
  /// current playback position.
  func selectTranslation(_ id: TranslationID) {
    guard id != selectedTranslationID else { return }
    selectedTranslationID = id
    let resumePosition = currentTime
    translationSelectionTask?.cancel()
    translationSelectionTask = Task { [weak self] in
      guard let self, let descriptor = self.currentDescriptor else { return }
      do {
        let source = try await self.sourceRepository.resolveInitialSource(
          for: descriptor, mode: self.watchMode, translation: id)
        try Task.checkCancellation()
        guard self.selectedTranslationID == id else { return }
        self.currentSource = source
        self.installedTranslationID = id
        self.install(source: source)
        self.player.play()
        // The replacement item starts at zero; restore the position once it is ready.
        if resumePosition > 0 {
          self.seekToResume(resumePosition)
        }
      } catch is CancellationError {
        return
      } catch {
        guard self.selectedTranslationID == id else { return }
        self.selectedTranslationID = self.installedTranslationID
        self.presentFailure(error.localizedDescription)
      }
    }
  }

  /// Lists the item's sideloadable subtitle files so the menu can offer them. Only the list is
  /// fetched here; a track's bytes are downloaded when the user picks it.
  private func loadExternalSubtitleTracks() {
    guard watchMode == .media else { return }
    let descriptor = currentDescriptor ?? sourceDescriptor
    externalSubtitleListTask?.cancel()
    externalSubtitleListTask = Task { [weak self] in
      guard let self else { return }
      let tracks = await self.sourceRepository.externalSubtitles(for: descriptor)
      guard !Task.isCancelled else { return }
      self.externalSubtitleTracks = tracks
      // A re-installed source (recovery, quality change) keeps the chosen track; a new episode
      // has different files, so a stale selection is dropped.
      if let selected = self.selectedExternalSubtitleTrackID,
         !tracks.contains(where: { $0.id == selected }) {
        self.selectExternalSubtitleTrack(nil)
      }
    }
  }

  /// Reads the materialized local .vtt (if any) and parses its cues for the overlay.
  private func loadExternalSubtitles(from url: URL?) {
    externalSubtitleCues = []
    externalSubtitlesEnabled = false
    guard let url, url.isFileURL,
          let data = try? Data(contentsOf: url)
    else { return }
    let cues = SubtitleCueParser.parse(data)
    Logger.app.debug("subtitle: parsed \(cues.count) cues from \(url.lastPathComponent)")
    externalSubtitleCues = cues
    externalSubtitlesEnabled = !cues.isEmpty
  }

  private var subtitleTask: Task<Void, Never>?
  private var externalSubtitleTask: Task<Void, Never>?
  private var externalSubtitleListTask: Task<Void, Never>?

  private func install(source: ResolvedPlaybackSource) {
    let subtitleURL = source.subtitleURL
    loadTranslationOptions(source: source)
    subtitleTask?.cancel()
    subtitleTask = Task { [weak self] in
      guard let local = await self?.sourceRepository.materializeSubtitle(for: subtitleURL) else { return }
      self?.loadExternalSubtitles(from: local)
    }
    loadExternalSubtitleTracks()
    didHandlePlaybackEnd = false
    _ = playerController.replaceCurrentItem(
      url: source.url,
      maximumResolution: watchMode == .media ? streamQuality.maxResolution : nil)
  }

  private func handlePlaybackFailure(_ item: AVPlayerItem) {
    guard player.currentItem === item else { return }
    let failureKind = PlaybackFailureDiagnostics.kind(for: item)
    let recoveryEligible = watchMode == .media && currentSource?.isRemoteMedia == true
    sourceTask?.cancel()
    sourceTask = Task { [weak self, weak item] in
      guard let self, let item else { return }
      // Whether this failure is recoverable is a provider playback-contract decision (kino.pub
      // refreshes expired signed URLs; other providers may not), so ask the source adapter.
      let signal = PlaybackFailureDiagnostics.signal(for: item)
      let diagnostics = await self.sourceRepository.failureMessage(
        nsError: signal.nsError,
        statusCode: signal.statusCode)
      guard recoveryEligible, await self.sourceRepository.canRecover(after: failureKind) else {
        self.presentFailure(diagnostics)
        await self.session.fail(diagnostics)
        await self.publishCurrentState()
        return
      }
      await self.recoverPlayback(after: item, diagnostics: diagnostics)
    }
  }

  private func recoverPlayback(after failedItem: AVPlayerItem, diagnostics: String) async {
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
    // With the budget exhausted the loop never ran, so there is no refresh error to report — the
    // player's own diagnostics are what the user (and the log) need.
    let message = lastError?.localizedDescription ?? diagnostics
    presentFailure(message)
    await session.fail(message)
    await publishCurrentState()
  }

  private func itemBecameReady(_ item: AVPlayerItem) async {
    guard player.currentItem === item else { return }
    await session.becameReady()
    await publishCurrentState()
    guard watchMode == .media else { return }
    await mediaPreferences.applyPreferredAudio(to: item, itemID: playItem.contentID)
    subtitleRestoreTask?.cancel()
    subtitleRestoreTask = await mediaPreferences.restorePreferredSubtitle(
      to: item,
      itemID: playItem.contentID)
    await publishMediaOptions(for: item)
  }

  private func publishMediaOptions(for item: AVPlayerItem) async {
    if let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) {
      // Providers without an in-stream language tag (Anime365 mp4 renditions) label the audio
      // option from the chosen translation's metadata instead of "unknown language".
      let languageLabel = currentSource?.audioLanguage
      audioOptions = group.options.enumerated().map {
        PlayerMediaOption(
          id: $0.offset,
          title: languageLabel ?? $0.element.displayName)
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
    guard playItem.episodeID != nil,
          let episode = PlaybackQueueNavigator(items: episodeQueue)
            .adjacent(to: playItem.navigationID, offset: offset)
    else { return false }
    player.pause()
    playItem = episode
    publishNowPlaying()
    continueTime = nil
    seedContinueTime()
    updateEpisodeNavigation()
    sourceTask?.cancel()
    translationSelectionTask?.cancel()
    sourceTask = Task { [weak self] in
      guard let self, !Task.isCancelled else { return }
      await self.prepareCurrentItem(autoplay: true)
    }
    return true
  }

  private func updateEpisodeNavigation() {
    guard playItem.episodeID != nil else {
      hasPreviousEpisode = false
      hasNextEpisode = false
      remoteCommands.update(hasPrevious: false, hasNext: false)
      return
    }
    let availability = PlaybackQueueNavigator(items: episodeQueue).availability(for: playItem.navigationID)
    hasPreviousEpisode = availability.previous
    hasNextEpisode = availability.next
    remoteCommands.update(hasPrevious: hasPreviousEpisode, hasNext: hasNextEpisode)
  }

  private func configureRemoteCommands() {
    remoteCommands.configure(
      onPlay: { [weak self] in self?.player.play() },
      onPause: { [weak self] in self?.player.pause() },
      onPrevious: { [weak self] in self?.playPreviousEpisode() },
      onNext: { [weak self] in self?.playNextEpisode() })
    publishNowPlaying()
  }

  /// Keeps Control Center in step. Called on rate/seek/duration changes only: the system
  /// extrapolates elapsed time from the published rate, so per-tick updates would be waste.
  private func publishNowPlaying() {
    remoteCommands.updateNowPlaying(
      title: playerTitle,
      subtitle: playerSubtitle,
      duration: duration,
      elapsed: currentTime,
      isPlaying: isPlaying)
  }

  private func seedContinueTime() {
    guard watchMode == .media,
          let entry = localProgressStore.entry(
            for: playItem.contentID,
            season: playItem.seasonNumber,
            episode: playItem.episodeNumber),
          entry.position > 0
    else { return }
    continueTime = entry.position
  }

  private func submitWatchMark(time: Int) {
    let mark = WatchProgressMark(
      id: playItem.contentID.integerValue ?? 0,
      provider: playItem.contentID.provider,
      video: playItem.episodeNumber,
      season: playItem.seasonNumber,
      time: time)
    if let index = pendingWatchMarks.lastIndex(where: { $0.identity == mark.identity }) {
      let pending = pendingWatchMarks[index]
      pendingWatchMarks[index] = WatchProgressMark(
        id: pending.id,
        provider: pending.provider,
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
    if watchProgressSync.canSyncResume(for: playItem.contentID) {
      // kino.pub: the server history keeps the finished title; the local resume point is dropped.
      localProgressStore.clear(playItem.contentID)
    } else {
      // Anime365 has no server history — the finished title stays in the LOCAL history.
      localProgressStore.recordFinished(
        contentID: playItem.contentID,
        season: playItem.seasonNumber,
        episode: playItem.episodeNumber,
        duration: duration)
    }
    libraryState.recordPlaybackFinished(
      itemId: playItem.contentID,
      episodeId: playItem.episodeID)
    submitWatchMark(time: Int(duration))
  }

  private var sourceDescriptor: PlaybackSourceDescriptor {
    PlaybackSourceDescriptor(
      contentID: playItem.contentID,
      mediaID: playItem.transportID,
      episodeID: playItem.episodeID,
      files: playItem.files,
      trailerURL: playItem.trailerURL,
      isThreeDimensional: false)
  }

  private func presentFailure(_ message: String) {
    playbackErrorTitle = "Playback failed"
    playbackError = message
    Logger.app.error("Playback failed: \(message)")
  }

  private func captureCurrentMediaSelection() async {
    guard watchMode == .media, let item = player.currentItem else { return }
    await mediaPreferences.captureSelection(from: item, itemID: playItem.contentID)
  }
}
