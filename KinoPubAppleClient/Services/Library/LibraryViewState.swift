//
//  LibraryViewState.swift
//  KinoPubAppleClient
//
//  @MainActor UI projection of the library: screens read synchronous snapshots mirrored from the
//  `LibraryRepository` actor and send intents through it. All mutation endpoints live behind the
//  repository's command journal — views/models never call bookmark/watch mutations directly.
//
//  Preserves the previous store's synchronous read surface while mutations become async intents,
//  and still owns the download-status façade (a live read over the existing download
//  stores) and watch-progress delegation — those stay separate sources joined here, per the plan.
//

import Foundation
import Combine
@preconcurrency import KinoPubBackend
import KinoPubDomain
import KinoPubKit

@MainActor
final class LibraryViewState: ObservableObject {

  enum DownloadStatus: Equatable {
    case none
    case downloading(Double)  // 0...1
    case downloaded
  }

  // MARK: - Mirrored authoritative state (from LibraryRepository snapshots)

  @Published private(set) var bookmarkFolders: [Bookmark] = []
  private var bookmarkFoldersLoaded = false
  private var bookmarkFoldersLoading = false
  /// The provider whose folder list is cached (the bookmark-folder session is kino.pub-only today;
  /// Anime365 bookmarks are local-first and will get their own session with the WorkKey layer).
  var bookmarkFoldersProviderID: ProviderID?

  /// Qualifies a numeric folder id with the cached session's provider. The session is kino.pub-only
  /// today; when the local-first Anime365 session lands this becomes provider-agnostic.
  func bookmarkFolderID(for folderId: Int) -> BookmarkFolderID? {
    BookmarkFolderID(provider: bookmarkFoldersProviderID ?? .kinoPub, integerValue: folderId)
  }
  @Published private var bookmarkFolderIdsByItem: [ContentID: [BookmarkFolderID]] = [:]
  private var snapshotRevision = 0
  @Published private var inWatchlistByItem: [ContentID: Bool] = [:]
  /// Emitted after a watchlist mutation commits remotely so cached Watching/New Episodes screens
  /// refetch from the same authoritative subscribed feed.
  let watchlistDidChange = PassthroughSubject<Void, Never>()
  @Published private var movieWatchedOverride: [ContentID: Bool] = [:]
  @Published private var episodeWatchedOverride: [EpisodeID: Bool] = [:]
  @Published private var audioPreferences: [ContentID: LibraryRepository.AudioPreference] = [:]
  @Published private var subtitlePreferences: [ContentID: LibraryRepository.SubtitlePreference] = [:]
  @Published private var userVotes: [ContentID: Bool] = [:]

  // MARK: - Façade dependencies (not owned — queried live)

  private let repository: LibraryRepository
  private let folderSession: any BookmarkFolderSessionProviding
  private let downloadManager: DownloadManager<DownloadMeta>
  private let downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>
  private let fileMetadata: any FileMetadataReading
  private var cancellables = Set<AnyCancellable>()

  private struct DownloadKey: Hashable {
    let contentID: ContentID
    let video: Int?
    let season: Int?
  }

  /// Provider-qualified completed-download index so equal numeric IDs cannot collide.
  private var downloadedKeys: Set<DownloadKey> = []

  init(
    repository: LibraryRepository,
    folderSession: any BookmarkFolderSessionProviding,
    downloadManager: DownloadManager<DownloadMeta>,
    downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>,
    fileMetadata: any FileMetadataReading
  ) {
    self.repository = repository
    self.folderSession = folderSession
    self.downloadManager = downloadManager
    self.downloadedFilesDatabase = downloadedFilesDatabase
    self.fileMetadata = fileMetadata
    rebuildDownloadedIndex()

    // Keep the synchronous mirror current with the authoritative actor state. The first snapshot
    // arrives asynchronously right after init, so the mirror is fully populated before any screen
    // reads it.
    let repository = self.repository
    Task { @MainActor in
      await repository.setSnapshotHandler { [weak self] snapshot in
        guard let self, snapshot.revision > self.snapshotRevision else { return }
        self.snapshotRevision = snapshot.revision
        self.bookmarkFolderIdsByItem = snapshot.bookmarkFolderIdsByItem
        self.inWatchlistByItem = snapshot.inWatchlistByItem
        self.movieWatchedOverride = snapshot.movieWatched
        self.episodeWatchedOverride = snapshot.episodeWatched
        self.audioPreferences = snapshot.audioPreferences
        self.subtitlePreferences = snapshot.subtitlePreferences
        self.userVotes = snapshot.userVotes
      }
    }

    // Republish the download managers' changes so any view observing the library updates live as
    // downloads progress/complete — mirrors what DownloadsCatalog does for the Downloads tab. Also
    // rebuild the completed-download index so per-card "downloaded" checks stay current and cheap.
    downloadManager.$activeDownloads
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in
        Task { @MainActor in
          await Task.yield()
          guard let self else { return }
          self.rebuildDownloadedIndex()
          self.objectWillChange.send()
        }
      }
      .store(in: &cancellables)
  }

  // MARK: - Bookmarks (folder membership) — reads

  private func bookmarkFolderIds(itemId: ContentID) -> Set<BookmarkFolderID> {
    Set(bookmarkFolderIdsByItem[itemId] ?? [])
  }

  /// Local-only memberships for a folder (providers without server folders, e.g. Anime365).
  func localItemIDs(in folderId: BookmarkFolderID) -> [ContentID] {
    bookmarkFolderIdsByItem
      .filter { $0.value.contains(folderId) }
      .map(\.key)
  }

  func isBookmarked(itemId: ContentID, folderId: BookmarkFolderID) -> Bool {
    bookmarkFolderIds(itemId: itemId).contains(folderId)
  }

  func isInAnyBookmarkFolder(itemId: ContentID) -> Bool {
    !(bookmarkFolderIdsByItem[itemId]?.isEmpty ?? true)
  }

  func bookmarkFolderIdsPublisher(itemId: ContentID) -> AnyPublisher<Set<BookmarkFolderID>, Never> {
    $bookmarkFolderIdsByItem
      .map { Set($0[itemId] ?? []) }
      .removeDuplicates()
      .eraseToAnyPublisher()
  }

  // MARK: - Watchlist — reads

  /// Optimistic watchlist membership, or nil if unknown (caller falls back to the server flag).
  func inWatchlist(itemId: ContentID) -> Bool? {
    inWatchlistByItem[itemId]
  }

  // MARK: - Watched (optimistic override over the server value) — reads

  /// Effective watched state for a movie: optimistic override if present, else the server's value.
  func movieWatched(itemId: ContentID, serverWatched: Bool) -> Bool {
    movieWatchedOverride[itemId] ?? serverWatched
  }

  /// Effective watched state for an episode: optimistic override if present, else the server's value.
  func episodeWatched(episodeId: EpisodeID, serverWatched: Bool) -> Bool {
    episodeWatchedOverride[episodeId] ?? serverWatched
  }

  // MARK: - Intents (the only mutation path; endpoints stay behind the repository journal)

  /// Optimistically flip folder membership; returns the new state (true = now in folder).
  /// Throws after the remote call fails or is cancelled (optimistic state already rolled back).
  @discardableResult
  func toggleBookmark(itemId: ContentID, folderId: BookmarkFolderID) async throws -> Bool {
    let target = !isBookmarked(itemId: itemId, folderId: folderId)
    try await setBookmark(itemId: itemId, folderId: folderId, isOn: target)
    return target
  }

  /// Force a membership value (used to revert after a failed server call).
  func setBookmark(itemId: ContentID, folderId: BookmarkFolderID, isOn: Bool) async throws {
    try await submit(LibraryCommand(itemId: itemId, kind: .bookmark(folderId: folderId),
                                    target: .bookmark(isOn), before: nil))
  }

  /// Optimistically flip watchlist membership; returns the new state.
  @discardableResult
  func toggleWatchlist(itemId: ContentID) async throws -> Bool {
    let target = !(inWatchlist(itemId: itemId) ?? false)
    try await setWatchlist(itemId: itemId, value: target)
    return target
  }

  func setWatchlist(itemId: ContentID, value: Bool) async throws {
    try await submit(LibraryCommand(itemId: itemId, kind: .watchlist,
                                    target: .watchlist(value), before: nil))
    watchlistDidChange.send()
  }

  func setMovieWatched(itemId: ContentID, value: Bool) async throws {
    try await submit(LibraryCommand(itemId: itemId, kind: .watched(.movie),
                                    target: .watched(value), before: nil))
  }

  /// Reflect natural playback completion synchronously; persistence and server reconciliation stay
  /// behind the repository, while the episode card can redraw before the player route is popped.
  func recordPlaybackFinished(itemId: ContentID, episodeId: EpisodeID?) {
    if let episodeId {
      episodeWatchedOverride[episodeId] = true
    } else {
      movieWatchedOverride[itemId] = true
    }
    Task { await repository.recordPlaybackFinished(itemId: itemId, episodeId: episodeId) }
  }

  /// Optimistically flip episode watched state; returns the new state.
  @discardableResult
  func toggleEpisodeWatched(itemId: ContentID, episodeId: EpisodeID, video: Int, season: Int) async throws -> Bool {
    let target = !(episodeWatchedOverride[episodeId] ?? false)
    try await setEpisodeWatched(itemId: itemId, episodeId: episodeId, video: video, season: season, value: target)
    return target
  }

  func setEpisodeWatched(itemId: ContentID, episodeId: EpisodeID, video: Int, season: Int, value: Bool) async throws {
    try await submit(LibraryCommand(
      itemId: itemId,
      kind: .watched(.episode(video: video, season: season, episodeId: episodeId)),
      target: .watched(value),
      before: nil))
  }

  /// Cast a like (`up: true` → like=1) or dislike. kino.pub votes are one-time; returns the
  /// server's response so the caller can adjust optimistic counts if the vote didn't count.
  func vote(itemId: ContentID, up: Bool) async throws -> ContentVoteResult {
    let outcome = await repository.submit(LibraryCommand(
      itemId: itemId, kind: .vote, target: .vote(up), before: nil))
    switch outcome {
    case .voteCommitted(let data):
      return data
    case .failed(let error):
      throw error
    case .cancelled:
      throw CancellationError()
    case .committed:
      throw LibraryError.unexpectedOutcome
    }
  }

  private func submit(_ command: LibraryCommand) async throws {
    let outcome = await repository.submit(command)
    switch outcome {
    case .committed, .voteCommitted:
      return
    case .failed(let error):
      throw error
    case .cancelled:
      throw CancellationError()
    }
  }

  enum LibraryError: Error {
    case unexpectedOutcome
    case invalidContentID(Int)
    case invalidEpisodeID(Int)
    case invalidFolderID(Int)
  }

  // MARK: - Account partitioning

  /// Switch the library to `key`'s persisted partition (nil = anonymous). Called by the
  /// composition root when the session becomes authorized.
  func activateAccount(key: String?) async {
    resetBookmarkFolderCache()
    await repository.activate(accountKey: key)
  }

  /// Clear in-memory user state and switch to the anonymous partition. Called on logout.
  func resetForLogout() async {
    resetBookmarkFolderCache()
    await repository.deactivate()
  }

  // MARK: - Remote synchronization

  /// Seed an item's library state from authoritative server data the first time we see it.
  func seedIfAbsent(itemId: ContentID, folderIds: [BookmarkFolderID], inWatchlist: Bool) async {
    await repository.seedIfAbsent(itemId: itemId, folderIds: folderIds, inWatchlist: inWatchlist)
  }

  func reconcileBookmarkMembership(itemId: ContentID, folderIds: [BookmarkFolderID]) async {
    await repository.reconcileBookmarkMembership(itemId: itemId, folderIds: folderIds)
  }

  func reconcileBookmarkFolder(folderId: BookmarkFolderID, itemIds: [ContentID]) async {
    await repository.reconcileBookmarkFolder(folderId: folderId, itemIds: itemIds)
  }

  /// Drop optimistic overrides that fresh server data now confirms.
  func reconcileWatched(movieItemId: ContentID, serverMovieWatched: Bool?, episodes: [(id: EpisodeID, watched: Bool)]) async {
    await repository.reconcileWatched(
      movieItemId: movieItemId,
      serverMovieWatched: serverMovieWatched,
      episodes: episodes)
  }

  // MARK: - Bookmark folders (session cache)

  func loadBookmarkFoldersIfNeeded(providerID: ProviderID) async {
    guard !bookmarkFoldersLoading else { return }
    guard !bookmarkFoldersLoaded || bookmarkFoldersProviderID != providerID else { return }
    await reloadBookmarkFolders(providerID: providerID)
  }

  func reloadBookmarkFolders(providerID: ProviderID) async {
    guard !bookmarkFoldersLoading else { return }
    bookmarkFoldersLoading = true
    defer { bookmarkFoldersLoading = false }
    do {
      bookmarkFolders = try await folderSession.fetchFolders(for: providerID)
      bookmarkFoldersLoaded = true
      bookmarkFoldersProviderID = providerID
    } catch {
      // Preserve the last successful session snapshot; feature models surface explicit errors.
    }
  }

  func createBookmarkFolder(title: String, providerID: ProviderID) async throws -> BookmarkFolderID {
    let folderID = try await folderSession.createFolder(title: title, providerID: providerID)
    await reloadBookmarkFolders(providerID: providerID)
    return folderID
  }

  func removeBookmarkFolder(id: BookmarkFolderID) async throws {
    try await folderSession.removeFolder(id: id)
    if let numericID = id.integerValue {
      bookmarkFolders.removeAll { $0.id == numericID }
    }
    await repository.removeBookmarkFolderMembership(id: id)
  }

  private func resetBookmarkFolderCache() {
    bookmarkFolders = []
    bookmarkFoldersLoaded = false
    bookmarkFoldersLoading = false
    bookmarkFoldersProviderID = nil
  }

  /// The API has no rename endpoint. Migrate without data loss: create the replacement, copy every
  /// item, then delete the original. A failed copy removes the replacement and preserves the source.
  func renameBookmarkFolder(
    id: BookmarkFolderID,
    title: String,
    itemIds: [ContentID]
  ) async throws -> BookmarkFolderID {
    let replacementID = try await createBookmarkFolder(title: title, providerID: id.provider)
    do {
      for itemID in itemIds {
        try await setBookmark(itemId: itemID, folderId: replacementID, isOn: true)
      }
      try await removeBookmarkFolder(id: id)
      return replacementID
    } catch {
      try? await removeBookmarkFolder(id: replacementID)
      throw error
    }
  }

  // MARK: - Audio track preference (озвучка) per item/series id

  func audioPreference(itemId: ContentID) -> LibraryRepository.AudioPreference? {
    audioPreferences[itemId]
  }

  func setAudioPreference(itemId: ContentID, _ preference: LibraryRepository.AudioPreference) async {
    await repository.setAudioPreference(itemId: itemId, preference)
  }

  // MARK: - Subtitle preference per item/series id

  func subtitlePreference(itemId: ContentID) -> LibraryRepository.SubtitlePreference? {
    subtitlePreferences[itemId]
  }

  func setSubtitlePreference(itemId: ContentID, _ preference: LibraryRepository.SubtitlePreference) async {
    await repository.setSubtitlePreference(itemId: itemId, preference)
  }

  // MARK: - Like / dislike (one-time vote, remembered locally)

  /// The user's remembered vote for an item: `true` = liked, `false` = disliked, nil = not voted.
  func userVote(itemId: ContentID) -> Bool? {
    userVotes[itemId]
  }

  // MARK: - Downloads (façade over existing stores/managers)

  func downloadStatus(itemId: ContentID, video: Int?, season: Int?) -> DownloadStatus {
    if isDownloaded(itemId: itemId, video: video, season: season) { return .downloaded }
    if let progress = activeDownloadProgress(itemId: itemId, video: video, season: season) {
      return .downloading(progress)
    }
    return .none
  }

  private func isDownloaded(itemId: ContentID, video: Int?, season: Int?) -> Bool {
    downloadedKeys.contains(DownloadKey(contentID: itemId, video: video, season: season))
  }

  /// Whether the title has ANY completed download (any episode/video) — for poster cards in lists,
  /// where the specific video/season isn't known.
  func isDownloadedAny(itemId: ContentID) -> Bool {
    downloadedKeys.contains { $0.contentID == itemId }
  }

  /// Whether the title has ANY in-flight download right now (any episode/video).
  func isDownloadingAny(itemId: ContentID) -> Bool {
    downloadManager.activeDownloads.values.contains {
      LegacyMediaIdentity.contentID(for: $0.metadata.id) == itemId
    }
  }

  /// Rebuild the completed-download index from the downloaded files database.
  private func rebuildDownloadedIndex() {
    var keys = Set<DownloadKey>()
    for file in (downloadedFilesDatabase.readData() ?? []) {
      let localURL = downloadedFilesDatabase.localFileURL(for: file)
      guard fileMetadata.fileExists(at: localURL),
            let contentID = LegacyMediaIdentity.contentID(for: file.metadata.id)
      else { continue }
      keys.insert(DownloadKey(
        contentID: contentID,
        video: file.metadata.video,
        season: file.metadata.season))
    }
    downloadedKeys = keys
  }

  /// Live progress [0,1] of an in-flight download for this item/episode, or nil if none.
  private func activeDownloadProgress(itemId: ContentID, video: Int?, season: Int?) -> Double? {
    if let mp4 = downloadManager.activeDownloads.values.first(where: {
      LegacyMediaIdentity.contentID(for: $0.metadata.id) == itemId
        && $0.metadata.video == video
        && $0.metadata.season == season
    }) {
      return Double(mp4.progress)
    }
    return nil
  }

}
