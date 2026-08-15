//
//  LibraryRepository.swift
//  KinoPubAppleClient
//
//  Authoritative owner of the user's "library" state (bookmark-folder membership, watchlist,
//  watched overrides, audio/subtitle preferences, remembered votes). Every mutation — optimistic
//  apply, synchronization, rollback — goes through one typed command journal here, so every screen
//  observes the same state.
//
//  Responsibilities split from the old `MediaLibraryStore`:
//   • LibraryRepository (this actor): authoritative local state, persistence, optimistic command
//     journal, and account partitioning. Remote behavior is injected as `LibrarySynchronizing`.
//   • LibraryViewState (@MainActor, observable): the UI projection plus bookmark-folder session,
//     download, and watch-progress façades.
//
//  Design notes:
//   • Commands carry an explicit target state; the repository snapshots the previous value itself
//     so rollback restores exactly what the user saw before the intent.
//   • Remote sends are serialized per (itemId, kind): at most one in flight, later intents queue.
//     A queued intent whose target equals the newest pending intent's target is coalesced away
//     (the pending flip already delivers that end state).
//   • Rollback runs only if the failing/cancelled command is still the latest applied one for its
//     (itemId, kind). A newer intent supersedes it — the newer command's own send/rollback owns
//     the end state from that point, so reverting the older command would corrupt the newer UI.
//   • On cancellation we cannot know whether the server committed, so we roll back the optimistic
//     state (as before) and rely on the next authoritative fetch (detail refetch, folder
//     membership reload) to reconcile — the same convergence the previous code depended on.
//

import Foundation
import OSLog
import KinoPubDomain

nonisolated private let libraryLog = Logger(subsystem: "app.kinopub.client", category: "library")

// MARK: - Snapshot

/// Immutable projection of everything the UI observes about library state. Emitted by the
/// repository after every change so the @MainActor view state can keep its mirror current.
nonisolated struct LibrarySnapshot: Sendable {
  var revision: Int
  var bookmarkFolderIdsByItem: [ContentID: [BookmarkFolderID]]
  var inWatchlistByItem: [ContentID: Bool]
  var movieWatched: [ContentID: Bool]
  var episodeWatched: [EpisodeID: Bool]
  var audioPreferences: [ContentID: LibraryRepository.AudioPreference]
  var subtitlePreferences: [ContentID: LibraryRepository.SubtitlePreference]
  var userVotes: [ContentID: Bool]
}

// MARK: - Commands

/// The mutation a caller wants applied. `target` is the desired end state; the repository
/// records `before` itself at submit time so rollback is exact.
nonisolated struct LibraryCommand: Identifiable, Sendable {
  enum Kind: Hashable, Sendable {
    case bookmark(folderId: BookmarkFolderID)
    case watchlist
    case watched(LibraryCommand.WatchedTarget)
    case vote
  }

  enum WatchedTarget: Hashable, Sendable {
    case movie
    case episode(video: Int, season: Int, episodeId: EpisodeID)
  }

  enum Target: Equatable, Sendable {
    case bookmark(Bool)
    case watchlist(Bool)
    case watched(Bool)
    case vote(Bool)

    var boolValue: Bool {
      switch self {
      case .bookmark(let v), .watchlist(let v), .watched(let v), .vote(let v): return v
      }
    }
  }

  enum Outcome: Sendable {
    case committed
    case voteCommitted(ContentVoteResult)
    case failed(Error)
    case cancelled
  }

  let id: UUID
  let itemId: ContentID
  let kind: Kind
  let target: Target
  /// Previous state before the optimistic apply; captured by the repository at submit time so
  /// rollback restores exactly what the user saw (nil = "no override / not present").
  var before: Target?

  init(id: UUID = UUID(), itemId: ContentID, kind: Kind, target: Target, before: Target?) {
    self.id = id
    self.itemId = itemId
    self.kind = kind
    self.target = target
    self.before = before
  }
}

// MARK: - Repository

actor LibraryRepository: LibraryReading, LibraryMutating {

  /// Remembered audio-track selection, captured from the AVPlayer's own media-selection option.
  struct AudioPreference: Codable, Equatable, Sendable {
    var displayName: String
    var languageTag: String?
    var index: Int
  }

  /// `isEnabled == false` preserves the user's explicit subtitle Off selection.
  struct SubtitlePreference: Codable, Equatable, Sendable {
    var isEnabled: Bool
    var displayName: String?
    var languageTag: String?
    var index: Int?
  }

  /// Per-item owned record: which bookmark folders contain it, watchlist membership.
  private struct Record: Codable {
    var bookmarkFolderIds: [BookmarkFolderID] = []
    var inWatchlist: Bool?
  }

  private struct LegacyRecord: Codable {
    var bookmarkFolderIds: [Int] = []
    var inWatchlist: Bool?
  }

  /// On-disk shape. `schemaVersion` guards future migrations; decoding tolerates missing new
  /// keys so an older file never wipes the rest of the library state.
  private struct Persisted: Codable {
    var schemaVersion: Int
    var records: [ContentID: Record]
    var movieWatched: [ContentID: Bool]
    var episodeWatched: [EpisodeID: Bool]
    var audioPreferences: [ContentID: AudioPreference]
    var subtitlePreferences: [ContentID: SubtitlePreference]?
    var userVotes: [ContentID: Bool]?

    static let currentVersion = 4

    init(records: [ContentID: Record], movieWatched: [ContentID: Bool], episodeWatched: [EpisodeID: Bool],
         audioPreferences: [ContentID: AudioPreference], subtitlePreferences: [ContentID: SubtitlePreference],
         userVotes: [ContentID: Bool]) {
      self.schemaVersion = Self.currentVersion
      self.records = records
      self.movieWatched = movieWatched
      self.episodeWatched = episodeWatched
      self.audioPreferences = audioPreferences
      self.subtitlePreferences = subtitlePreferences
      self.userVotes = userVotes
    }
  }

  /// Persistence shape used through schema v2. Numeric keys are qualified as kino.pub during
  /// decoding so existing account partitions survive the provider-aware migration.
  private struct LegacyV2Persisted: Codable {
    var schemaVersion: Int
    var records: [Int: LegacyRecord]
    var movieWatched: [Int: Bool]
    var episodeWatched: [Int: Bool]
    var audioPreferences: [Int: AudioPreference]
    var subtitlePreferences: [Int: SubtitlePreference]?
    var userVotes: [Int: Bool]?
  }

  private struct LegacyV3Persisted: Codable {
    var schemaVersion: Int
    var records: [ContentID: LegacyRecord]
    var movieWatched: [ContentID: Bool]
    var episodeWatched: [EpisodeID: Bool]
    var audioPreferences: [ContentID: AudioPreference]
    var subtitlePreferences: [ContentID: SubtitlePreference]?
    var userVotes: [ContentID: Bool]?
  }

  private struct PipelineKey: Hashable {
    let generation: Int
    let itemId: ContentID
    let kind: LibraryCommand.Kind
  }

  /// One serialized send-queue per (account generation, itemId, kind). Repeated equivalent
  /// intents attach to the same command ID and therefore receive the same network outcome.
  private final class Pipeline {
    var inFlight: LibraryCommand?
    var queue: [LibraryCommand] = []
    var continuations: [UUID: [CheckedContinuation<LibraryCommand.Outcome, Never>]] = [:]
    var task: Task<Void, Never>?
  }

  // MARK: - Owned state

  private var records: [ContentID: Record] = [:]
  private var movieWatchedOverride: [ContentID: Bool] = [:]
  private var episodeWatchedOverride: [EpisodeID: Bool] = [:]
  private var audioPreferences: [ContentID: AudioPreference] = [:]
  private var subtitlePreferences: [ContentID: SubtitlePreference] = [:]
  private var userVotes: [ContentID: Bool] = [:]

  /// Journal: serialized per (account generation, itemId, kind). A generation boundary prevents
  /// an old account's late completion from changing or persisting the newly active account.
  private var pipelines: [PipelineKey: Pipeline] = [:]
  private var accountGeneration = 0
  private var hasLoaded = false
  private var snapshotRevision = 0

  // MARK: - Dependencies

  private let synchronizer: any LibrarySynchronizing
  /// Base persistence URL; per-account partitions derive sibling filenames from it.
  private let baseFileURL: URL?
  private var activeAccount: String?
  private var onSnapshot: (@MainActor (LibrarySnapshot) -> Void)?

  init(
    synchronizer: any LibrarySynchronizing,
    persistenceFileURL: URL?
  ) {
    self.synchronizer = synchronizer
    self.baseFileURL = persistenceFileURL
  }

  // MARK: - UI projection subscription

  func setSnapshotHandler(_ handler: @escaping @MainActor (LibrarySnapshot) -> Void) {
    onSnapshot = handler
    ensureLoaded()
    emitSnapshot()
  }

  private func ensureLoaded() {
    guard !hasLoaded else { return }
    load()
    hasLoaded = true
  }

  private func emitSnapshot() {
    snapshotRevision += 1
    let snapshot = LibrarySnapshot(
      revision: snapshotRevision,
      bookmarkFolderIdsByItem: records.mapValues { $0.bookmarkFolderIds },
      inWatchlistByItem: records.compactMapValues { $0.inWatchlist },
      movieWatched: movieWatchedOverride,
      episodeWatched: episodeWatchedOverride,
      audioPreferences: audioPreferences,
      subtitlePreferences: subtitlePreferences,
      userVotes: userVotes)
    guard let onSnapshot else { return }
    Task { @MainActor in
      onSnapshot(snapshot)
    }
  }

  // MARK: - Account partitioning

  /// Atomically switch account partitions. Unconfirmed optimistic work from the old generation is
  /// rolled back and cancelled before its confirmed state is persisted. Late task completions are
  /// generation-scoped and cannot touch the new account.
  func activate(accountKey: String?) {
    guard let accountKey, !accountKey.isEmpty else {
      deactivate()
      return
    }
    guard accountKey != activeAccount else { return }
    ensureLoaded()
    let targetURL = persistenceURL(accountKey: accountKey)
    let shouldMigrateLegacy = activeAccount == nil
      && targetURL.map { !FileManager.default.fileExists(atPath: $0.path) } == true
      && baseFileURL.map { FileManager.default.fileExists(atPath: $0.path) } == true

    cancelPipelinesForAccountChange()
    let legacyState = shouldMigrateLegacy ? currentPersistedState() : nil
    persist()
    accountGeneration += 1
    activeAccount = accountKey
    resetOwnedState()
    if let legacyState {
      apply(legacyState)
      persist()
      removeLegacyPersistence()
    } else {
      load()
    }
    hasLoaded = true
    emitSnapshot()
  }

  /// Called on logout: persist the confirmed account state, cancel outstanding mutations, then
  /// expose an empty anonymous projection. No previous account's data is loaded into memory.
  func deactivate() {
    cancelPipelinesForAccountChange()
    persist()
    accountGeneration += 1
    activeAccount = nil
    resetOwnedState()
    removeLegacyPersistence()
    hasLoaded = true
    emitSnapshot()
  }

  private func cancelPipelinesForAccountChange() {
    let current = pipelines.filter { $0.key.generation == accountGeneration }
    for (_, pipeline) in current {
      if let base = pipeline.inFlight ?? pipeline.queue.first {
        rollback(base)
      }
      pipeline.task?.cancel()
      for waiters in pipeline.continuations.values {
        for waiter in waiters { waiter.resume(returning: .cancelled) }
      }
    }
    pipelines = pipelines.filter { $0.key.generation != accountGeneration }
  }

  private func resetOwnedState() {
    records = [:]
    movieWatchedOverride = [:]
    episodeWatchedOverride = [:]
    audioPreferences = [:]
    subtitlePreferences = [:]
    userVotes = [:]
  }

  private var fileURL: URL? {
    persistenceURL(accountKey: activeAccount)
  }

  private func persistenceURL(accountKey: String?) -> URL? {
    guard let baseFileURL else { return nil }
    guard let accountKey, !accountKey.isEmpty else { return baseFileURL }
    return baseFileURL
      .deletingLastPathComponent()
      .appendingPathComponent("\(baseFileURL.deletingPathExtension().lastPathComponent).\(accountKey).json")
  }

  private func removeLegacyPersistence() {
    guard let baseFileURL else { return }
    try? FileManager.default.removeItem(at: baseFileURL)
    try? FileManager.default.removeItem(at: baseFileURL.appendingPathExtension("bak"))
  }

  // MARK: - Synchronous reads (authoritative)

  func bookmarkFolderIds(itemId: ContentID) -> [BookmarkFolderID] {
    records[itemId]?.bookmarkFolderIds ?? []
  }

  func isBookmarked(itemId: ContentID, folderId: BookmarkFolderID) -> Bool {
    records[itemId]?.bookmarkFolderIds.contains(folderId) ?? false
  }

  func isInAnyBookmarkFolder(itemId: ContentID) -> Bool {
    !(records[itemId]?.bookmarkFolderIds.isEmpty ?? true)
  }

  func inWatchlist(itemId: ContentID) -> Bool? {
    records[itemId]?.inWatchlist
  }

  func movieWatched(itemId: ContentID) -> Bool? {
    movieWatchedOverride[itemId]
  }

  func episodeWatched(episodeId: EpisodeID) -> Bool? {
    episodeWatchedOverride[episodeId]
  }

  func audioPreference(itemId: ContentID) -> AudioPreference? {
    audioPreferences[itemId]
  }

  func subtitlePreference(itemId: ContentID) -> SubtitlePreference? {
    subtitlePreferences[itemId]
  }

  func userVote(itemId: ContentID) -> Bool? {
    userVotes[itemId]
  }

  // MARK: - Provider-neutral Domain capabilities

  func state(for contentID: ContentID) -> LibraryItemState {
    let folderIDs = Set(records[contentID]?.bookmarkFolderIds ?? [])
    return LibraryItemState(
      contentID: contentID,
      bookmarkFolderIDs: folderIDs,
      inWatchlist: records[contentID]?.inWatchlist,
      watched: movieWatchedOverride[contentID])
  }

  func apply(_ mutation: LibraryMutation, to contentID: ContentID) async throws {
    let kind: LibraryCommand.Kind
    let target: LibraryCommand.Target
    switch mutation {
    case .bookmark(let folderID, let isOn):
      guard folderID.provider == contentID.provider else {
        throw MutationMappingError.invalidFolderID(folderID)
      }
      kind = .bookmark(folderId: folderID)
      target = .bookmark(isOn)
    case .watchlist(let isOn):
      kind = .watchlist
      target = .watchlist(isOn)
    case .movieWatched(let isWatched):
      kind = .watched(.movie)
      target = .watched(isWatched)
    case .episodeWatched(let locator, let isWatched):
      guard locator.id.provider == contentID.provider,
            let video = locator.providerAssetID.flatMap(Int.init),
            let season = locator.seasonNumber
      else { throw MutationMappingError.invalidEpisode(locator) }
      kind = .watched(.episode(video: video, season: season, episodeId: locator.id))
      target = .watched(isWatched)
    case .vote(let isPositive):
      kind = .vote
      target = .vote(isPositive)
    }

    switch await submit(LibraryCommand(
      itemId: contentID,
      kind: kind,
      target: target,
      before: nil)) {
    case .committed, .voteCommitted:
      return
    case .failed(let error):
      throw error
    case .cancelled:
      throw CancellationError()
    }
  }

  // MARK: - Remote synchronization (authoritative seeds/reconciliation)

  /// Seed an item from a detail response only when no shared state exists yet. A response may have
  /// started before a user mutation and arrived after it completed, so treating every detail load
  /// as reconciliation would overwrite the newer command. Explicit membership/folder reconcile
  /// APIs below are used where the caller fetched authoritative state for that purpose.
  func seedIfAbsent(itemId: ContentID, folderIds: [BookmarkFolderID], inWatchlist: Bool) {
    ensureLoaded()
    guard records[itemId] == nil else { return }
    records[itemId] = Record(bookmarkFolderIds: folderIds.sorted(), inWatchlist: inWatchlist)
    persist()
    emitSnapshot()
  }

  /// Reconcile just bookmark-folder membership (used by Search, which fetches this endpoint
  /// independently). Existing optimistic commands remain the source of truth for their folders.
  func reconcileBookmarkMembership(itemId: ContentID, folderIds: [BookmarkFolderID]) {
    ensureLoaded()
    reconcileBookmarkMembership(itemId: itemId, folderIds: folderIds, emit: true)
  }

  private func reconcileBookmarkMembership(itemId: ContentID, folderIds: [BookmarkFolderID], emit: Bool) {
    var record = records[itemId] ?? Record()
    var membership = Set(record.bookmarkFolderIds)
    let authoritative = Set(folderIds)
    for folderId in membership.union(authoritative) {
      let key = PipelineKey(
        generation: accountGeneration,
        itemId: itemId,
        kind: .bookmark(folderId: folderId))
      guard pipelines[key] == nil else { continue }
      if authoritative.contains(folderId) {
        membership.insert(folderId)
      } else {
        membership.remove(folderId)
      }
    }
    record.bookmarkFolderIds = membership.sorted()
    records[itemId] = record
    if emit {
      persist()
      emitSnapshot()
    }
  }

  /// Reconcile the authoritative contents of one bookmark folder. This makes removal from a
  /// folder a known set-to-false operation and keeps poster/detail/search projections aligned.
  func reconcileBookmarkFolder(folderId: BookmarkFolderID, itemIds: [ContentID]) {
    ensureLoaded()
    let authoritative = Set(itemIds)
    let candidates = authoritative.union(records.compactMap { itemId, record in
      record.bookmarkFolderIds.contains(folderId) ? itemId : nil
    })
    for itemId in candidates {
      let key = PipelineKey(
        generation: accountGeneration,
        itemId: itemId,
        kind: .bookmark(folderId: folderId))
      guard pipelines[key] == nil else { continue }
      var record = records[itemId] ?? Record()
      var membership = Set(record.bookmarkFolderIds)
      if authoritative.contains(itemId) {
        membership.insert(folderId)
      } else {
        membership.remove(folderId)
      }
      record.bookmarkFolderIds = membership.sorted()
      records[itemId] = record
    }
    persist()
    emitSnapshot()
  }

  /// Project a completed playback immediately while the mark-time request converges remotely.
  /// This is not a watched-toggle command: normal playback completion is reported through
  /// `/watching/marktime`, and the next detail response clears this override once it agrees.
  func recordPlaybackFinished(itemId: ContentID, episodeId: EpisodeID?) {
    ensureLoaded()
    if let episodeId {
      episodeWatchedOverride[episodeId] = true
    } else {
      movieWatchedOverride[itemId] = true
    }
    persist()
    emitSnapshot()
  }

  /// Drop optimistic overrides that fresh server data now confirms; overrides that still differ
  /// (a toggle still in flight) are kept so the server drives again once it agrees.
  func reconcileWatched(movieItemId: ContentID, serverMovieWatched: Bool?, episodes: [(id: EpisodeID, watched: Bool)]) {
    ensureLoaded()
    var changed = false
    if let server = serverMovieWatched, movieWatchedOverride[movieItemId] == server {
      movieWatchedOverride[movieItemId] = nil
      changed = true
    }
    for episode in episodes where episodeWatchedOverride[episode.id] == episode.watched {
      episodeWatchedOverride[episode.id] = nil
      changed = true
    }
    if changed {
      persist()
      emitSnapshot()
    }
  }

  /// Clear local membership after a folder adapter confirms deletion.
  func removeBookmarkFolderMembership(id: BookmarkFolderID) {
    ensureLoaded()
    for (itemId, var record) in records where record.bookmarkFolderIds.contains(id) {
      record.bookmarkFolderIds.removeAll { $0 == id }
      records[itemId] = record
    }
    persist()
    emitSnapshot()
  }

  // MARK: - Commands (the one mutation path)

  /// Optimistically apply `target`, then send exactly one remote mutation, serialized per
  /// account/(itemId, kind). Equivalent repeated intents share the original command's outcome.
  @discardableResult
  func submit(_ intent: LibraryCommand) async -> LibraryCommand.Outcome {
    ensureLoaded()
    let key = PipelineKey(
      generation: accountGeneration,
      itemId: intent.itemId,
      kind: intent.kind)
    let pipeline = pipelines[key] ?? Pipeline()

    // Compare only with the newest desired state. If an opposite command is already queued, an
    // intent matching the in-flight target is not redundant: it supersedes that queued target.
    if let newest = pipeline.queue.last ?? pipeline.inFlight,
       newest.target == intent.target {
      return await withCheckedContinuation { continuation in
        pipeline.continuations[newest.id, default: []].append(continuation)
        pipelines[key] = pipeline
      }
    }

    var command = intent
    command.before = capturedBefore(for: command)

    // Blind-toggle endpoints must not be called when authoritative local state already equals an
    // explicit target. Unknown state still sends (e.g. removing an item directly from a folder).
    if isKnownNoOp(command) {
      return .committed
    }

    applyOptimistic(command)
    emitSnapshot()
    return await withCheckedContinuation { continuation in
      pipeline.queue.append(command)
      pipeline.continuations[command.id, default: []].append(continuation)
      pipelines[key] = pipeline
      drain(key)
    }
  }

  private func isKnownNoOp(_ command: LibraryCommand) -> Bool {
    switch command.kind {
    case .bookmark(let folderId):
      guard records[command.itemId] != nil else { return false }
      return isBookmarked(itemId: command.itemId, folderId: folderId) == command.target.boolValue
    case .watchlist:
      guard let current = inWatchlist(itemId: command.itemId) else { return false }
      return current == command.target.boolValue
    case .watched, .vote:
      return false
    }
  }

  /// Capture the authoritative previous state for a command's rollback.
  private func capturedBefore(for command: LibraryCommand) -> LibraryCommand.Target? {
    switch command.kind {
    case .bookmark(let folderId):
      return .bookmark(isBookmarked(itemId: command.itemId, folderId: folderId))
    case .watchlist:
      return .watchlist(inWatchlist(itemId: command.itemId) ?? false)
    case .watched(.movie):
      return movieWatchedOverride[command.itemId].map { .watched($0) }
    case .watched(.episode(_, _, let episodeId)):
      return episodeWatchedOverride[episodeId].map { .watched($0) }
    case .vote:
      return userVotes[command.itemId].map { .vote($0) }
    }
  }

  private func applyOptimistic(_ command: LibraryCommand) {
    switch command.kind {
    case .bookmark(let folderId):
      var record = records[command.itemId] ?? Record()
      var set = Set(record.bookmarkFolderIds)
      if command.target.boolValue { set.insert(folderId) } else { set.remove(folderId) }
      record.bookmarkFolderIds = set.sorted()
      records[command.itemId] = record
    case .watchlist:
      var record = records[command.itemId] ?? Record()
      record.inWatchlist = command.target.boolValue
      records[command.itemId] = record
    case .watched(.movie):
      movieWatchedOverride[command.itemId] = command.target.boolValue
    case .watched(.episode(_, _, let episodeId)):
      episodeWatchedOverride[episodeId] = command.target.boolValue
    case .vote:
      userVotes[command.itemId] = command.target.boolValue
    }
  }

  private func rollback(_ command: LibraryCommand) {
    switch command.kind {
    case .bookmark(let folderId):
      let wasOn = command.before?.boolValue ?? false
      var record = records[command.itemId] ?? Record()
      var set = Set(record.bookmarkFolderIds)
      if wasOn { set.insert(folderId) } else { set.remove(folderId) }
      record.bookmarkFolderIds = set.sorted()
      records[command.itemId] = record
    case .watchlist:
      var record = records[command.itemId] ?? Record()
      record.inWatchlist = command.before?.boolValue
      records[command.itemId] = record
    case .watched(.movie):
      if let before = command.before?.boolValue {
        movieWatchedOverride[command.itemId] = before
      } else {
        movieWatchedOverride[command.itemId] = nil
      }
    case .watched(.episode(_, _, let episodeId)):
      if let before = command.before?.boolValue {
        episodeWatchedOverride[episodeId] = before
      } else {
        episodeWatchedOverride[episodeId] = nil
      }
    case .vote:
      if let before = command.before?.boolValue {
        userVotes[command.itemId] = before
      } else {
        userVotes[command.itemId] = nil
      }
    }
  }

  private func drain(_ key: PipelineKey) {
    guard let pipeline = pipelines[key], pipeline.inFlight == nil, !pipeline.queue.isEmpty else { return }
    let command = pipeline.queue.removeFirst()
    pipeline.inFlight = command
    let synchronizer = synchronizer
    pipeline.task = Task {
      let outcome = await Self.execute(command, synchronizer: synchronizer)
      self.complete(command, key: key, outcome: outcome)
    }
  }

  private enum MutationMappingError: Error {
    case invalidFolderID(BookmarkFolderID)
    case invalidEpisode(LibraryEpisodeLocator)
  }

  private nonisolated static func execute(
    _ command: LibraryCommand,
    synchronizer: any LibrarySynchronizing
  ) async -> LibraryCommand.Outcome {
    do {
      let mutation: LibraryMutation
      switch command.kind {
      case .bookmark(let folderId):
        // The folder session may belong to a different provider than the item (Anime365 items are
        // bookmarked into the kino.pub folder session); the local store keeps the pair as-is.
        mutation = .bookmark(
          folderID: folderId,
          isOn: command.target.boolValue)
      case .watchlist:
        mutation = .watchlist(isOn: command.target.boolValue)
      case .watched(.movie):
        mutation = .movieWatched(isWatched: command.target.boolValue)
      case .watched(.episode(let video, let season, let episodeId)):
        mutation = .episodeWatched(
          locator: LibraryEpisodeLocator(
            id: episodeId,
            seasonNumber: season,
            providerAssetID: String(video)),
          isWatched: command.target.boolValue)
      case .vote:
        mutation = .vote(isPositive: command.target.boolValue)
      }

      switch try await synchronizer.synchronize(mutation, for: command.itemId) {
      case .committed:
        return .committed
      case .voteCommitted(let result):
        return .voteCommitted(result)
      }
    } catch is CancellationError {
      return .cancelled
    } catch {
      return .failed(error)
    }
  }

  private func complete(_ command: LibraryCommand, key: PipelineKey, outcome: LibraryCommand.Outcome) {
    guard let pipeline = pipelines[key] else { return }
    pipeline.task = nil

    switch outcome {
    case .failed, .cancelled:
      // Every queued command depends on this blind toggle having committed. Restore the state from
      // before it, fail/cancel all dependent callers, and drop the queue rather than sending a
      // toggle against an unknown server state.
      if key.generation == accountGeneration {
        rollback(command)
        persist()
        emitSnapshot()
      }
      let queuedIDs = pipeline.queue.map(\.id)
      pipeline.queue = []
      resumeWaiters(pipeline.continuations.removeValue(forKey: command.id) ?? [], with: outcome)
      for id in queuedIDs {
        resumeWaiters(pipeline.continuations.removeValue(forKey: id) ?? [], with: outcome)
      }
    case .committed, .voteCommitted:
      // Local state already reflects the newest queued intent. Persist only when this key has no
      // unconfirmed successor; otherwise a crash could restore that successor as confirmed state.
      if key.generation == accountGeneration, pipeline.queue.isEmpty {
        persist()
      }
      resumeWaiters(pipeline.continuations.removeValue(forKey: command.id) ?? [], with: outcome)
    }

    pipeline.inFlight = nil
    if pipeline.queue.isEmpty {
      pipelines[key] = nil
    } else {
      drain(key)
    }
  }

  private func resumeWaiters(
    _ waiters: [CheckedContinuation<LibraryCommand.Outcome, Never>],
    with outcome: LibraryCommand.Outcome
  ) {
    for waiter in waiters { waiter.resume(returning: outcome) }
  }

  // MARK: - Preferences (non-command persistence)

  func setAudioPreference(itemId: ContentID, _ preference: AudioPreference) {
    ensureLoaded()
    guard audioPreferences[itemId] != preference else { return }
    audioPreferences[itemId] = preference
    persist()
    emitSnapshot()
  }

  func setSubtitlePreference(itemId: ContentID, _ preference: SubtitlePreference) {
    ensureLoaded()
    guard subtitlePreferences[itemId] != preference else { return }
    subtitlePreferences[itemId] = preference
    persist()
    emitSnapshot()
  }

  // MARK: - Persistence (actor-owned; never on the main thread)

  private func load() {
    let persisted = Self.loadPersisted(fileURL: baseFileURL, accountKey: activeAccount)
    apply(persisted)
  }

  private func apply(_ persisted: Persisted) {
    records = persisted.records
    movieWatchedOverride = persisted.movieWatched
    episodeWatchedOverride = persisted.episodeWatched
    audioPreferences = persisted.audioPreferences
    subtitlePreferences = persisted.subtitlePreferences ?? [:]
    userVotes = persisted.userVotes ?? [:]
  }

  /// Nonisolated pure loader: primary file first, then the backup; unreadable/corrupt files are
  /// moved aside for debugging and a fresh empty state is returned rather than crashing.
  private nonisolated static func loadPersisted(fileURL: URL?, accountKey: String?) -> Persisted {
    guard let fileURL else {
      return Persisted(records: [:], movieWatched: [:], episodeWatched: [:],
                       audioPreferences: [:], subtitlePreferences: [:], userVotes: [:])
    }
    let resolvedURL: URL
    if let accountKey, !accountKey.isEmpty {
      resolvedURL = fileURL
        .deletingLastPathComponent()
        .appendingPathComponent("\(fileURL.deletingPathExtension().lastPathComponent).\(accountKey).json")
    } else {
      resolvedURL = fileURL
    }
    let backup = resolvedURL.appendingPathExtension("bak")
    if let data = try? Data(contentsOf: resolvedURL),
       let decoded = decodePersisted(data) {
      return decoded
    }
    if let data = try? Data(contentsOf: backup),
       let decoded = decodePersisted(data) {
      libraryLog.warning("Recovered library state from backup after primary file was unreadable")
      // Rewrite the primary from the recovered backup so the next load is direct.
      if let encoded = try? JSONEncoder().encode(decoded) {
        try? encoded.write(to: resolvedURL, options: .atomic)
      }
      return decoded
    }
    // Unreadable/corrupt primary and no usable backup: preserve the corrupt file for debugging
    // and start fresh rather than crash or silently keep stale state.
    if FileManager.default.fileExists(atPath: resolvedURL.path) {
      let stamp = Int(Date().timeIntervalSince1970)
      let corruptURL = resolvedURL.appendingPathExtension("corrupt-\(stamp)")
      try? FileManager.default.moveItem(at: resolvedURL, to: corruptURL)
      libraryLog.error("Library state file was corrupt; moved to \(corruptURL.lastPathComponent) and starting fresh")
    }
    return Persisted(records: [:], movieWatched: [:], episodeWatched: [:],
                     audioPreferences: [:], subtitlePreferences: [:], userVotes: [:])
  }

  private nonisolated static func decodePersisted(_ data: Data) -> Persisted? {
    if let decoded = try? JSONDecoder().decode(Persisted.self, from: data),
       decoded.schemaVersion == Persisted.currentVersion {
      return decoded
    }
    if let legacy = try? JSONDecoder().decode(LegacyV3Persisted.self, from: data),
       legacy.schemaVersion == 3,
       let records = qualifyFolderIDs(legacy.records) {
      return Persisted(
        records: records,
        movieWatched: legacy.movieWatched,
        episodeWatched: legacy.episodeWatched,
        audioPreferences: legacy.audioPreferences,
        subtitlePreferences: legacy.subtitlePreferences ?? [:],
        userVotes: legacy.userVotes ?? [:])
    }
    guard let legacy = try? JSONDecoder().decode(LegacyV2Persisted.self, from: data),
          legacy.schemaVersion <= 2,
          let legacyRecords = qualifyKinoPubKeys(legacy.records),
          let records = qualifyFolderIDs(legacyRecords),
          let movieWatched = qualifyKinoPubKeys(legacy.movieWatched),
          let episodeWatched = qualifyKinoPubEpisodeKeys(legacy.episodeWatched),
          let audioPreferences = qualifyKinoPubKeys(legacy.audioPreferences),
          let subtitlePreferences = qualifyKinoPubKeys(legacy.subtitlePreferences ?? [:]),
          let userVotes = qualifyKinoPubKeys(legacy.userVotes ?? [:])
    else { return nil }
    return Persisted(
      records: records,
      movieWatched: movieWatched,
      episodeWatched: episodeWatched,
      audioPreferences: audioPreferences,
      subtitlePreferences: subtitlePreferences,
      userVotes: userVotes)
  }

  private nonisolated static func qualifyFolderIDs(
    _ records: [ContentID: LegacyRecord]
  ) -> [ContentID: Record]? {
    var qualified: [ContentID: Record] = [:]
    for (contentID, record) in records {
      let folderIDs = record.bookmarkFolderIds.compactMap {
        BookmarkFolderID(provider: contentID.provider, integerValue: $0)
      }
      guard folderIDs.count == record.bookmarkFolderIds.count else { return nil }
      qualified[contentID] = Record(
        bookmarkFolderIds: folderIDs,
        inWatchlist: record.inWatchlist)
    }
    return qualified
  }

  private nonisolated static func qualifyKinoPubEpisodeKeys<Value>(
    _ values: [Int: Value]
  ) -> [EpisodeID: Value]? {
    var qualified: [EpisodeID: Value] = [:]
    for (numericID, value) in values {
      guard let episodeID = EpisodeID(provider: .kinoPub, integerValue: numericID) else {
        return nil
      }
      qualified[episodeID] = value
    }
    return qualified
  }

  private nonisolated static func qualifyKinoPubKeys<Value>(
    _ values: [Int: Value]
  ) -> [ContentID: Value]? {
    var qualified: [ContentID: Value] = [:]
    for (numericID, value) in values {
      guard let contentID = ContentID(provider: .kinoPub, integerValue: numericID) else {
        return nil
      }
      qualified[contentID] = value
    }
    return qualified
  }

  private func currentPersistedState() -> Persisted {
    Persisted(
      records: records,
      movieWatched: movieWatchedOverride,
      episodeWatched: episodeWatchedOverride,
      audioPreferences: audioPreferences,
      subtitlePreferences: subtitlePreferences,
      userVotes: userVotes)
  }

  private func persist() {
    guard let fileURL else { return }
    guard let data = try? JSONEncoder().encode(currentPersistedState()) else {
      libraryLog.error("Failed to encode library state")
      return
    }
    save(data, to: fileURL)
    save(data, to: fileURL.appendingPathExtension("bak"))
  }

  /// Atomic write; the actor owns this so no persistence ever runs on the main thread.
  private func save(_ data: Data, to url: URL) {
    do {
      try data.write(to: url, options: .atomic)
    } catch {
      libraryLog.error("Failed to persist library state to \(url.lastPathComponent): \(error)")
    }
  }
}
