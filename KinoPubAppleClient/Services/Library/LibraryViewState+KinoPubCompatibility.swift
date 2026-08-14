import Combine
import Foundation
import KinoPubDomain

/// Compatibility bridge for features that still expose kino.pub transport identifiers.
/// Provider-aware features use the `ContentID` overloads on `LibraryViewState` directly.
@MainActor
extension LibraryViewState {
  // MARK: - Transitional kino.pub numeric-ID boundary

  private static func kinoPubContentID(_ itemID: Int) -> ContentID? {
    ContentID(provider: .kinoPub, integerValue: itemID)
  }

  private static func kinoPubEpisodeID(_ episodeID: Int) -> EpisodeID? {
    EpisodeID(provider: .kinoPub, integerValue: episodeID)
  }

  private static func kinoPubFolderID(_ folderID: Int) -> BookmarkFolderID? {
    BookmarkFolderID(provider: .kinoPub, integerValue: folderID)
  }

  func isBookmarked(itemId: Int, folderId: Int) -> Bool {
    guard let contentID = Self.kinoPubContentID(itemId),
          let qualifiedFolderID = Self.kinoPubFolderID(folderId)
    else { return false }
    return isBookmarked(itemId: contentID, folderId: qualifiedFolderID)
  }

  func isInAnyBookmarkFolder(itemId: Int) -> Bool {
    Self.kinoPubContentID(itemId).map { isInAnyBookmarkFolder(itemId: $0) } ?? false
  }

  func bookmarkFolderIdsPublisher(itemId: Int) -> AnyPublisher<Set<Int>, Never> {
    guard let contentID = Self.kinoPubContentID(itemId) else {
      return Just([]).eraseToAnyPublisher()
    }
    return bookmarkFolderIdsPublisher(itemId: contentID)
      .map { Set($0.compactMap(\.integerValue)) }
      .eraseToAnyPublisher()
  }

  func inWatchlist(itemId: Int) -> Bool? {
    Self.kinoPubContentID(itemId).flatMap { inWatchlist(itemId: $0) }
  }

  func movieWatched(itemId: Int, serverWatched: Bool) -> Bool {
    Self.kinoPubContentID(itemId).map {
      movieWatched(itemId: $0, serverWatched: serverWatched)
    } ?? serverWatched
  }

  func episodeWatched(episodeId: Int, serverWatched: Bool) -> Bool {
    Self.kinoPubEpisodeID(episodeId).map {
      episodeWatched(episodeId: $0, serverWatched: serverWatched)
    } ?? serverWatched
  }

  func toggleBookmark(itemId: Int, folderId: Int) async throws -> Bool {
    guard let contentID = Self.kinoPubContentID(itemId) else {
      throw LibraryError.invalidContentID(itemId)
    }
    guard let qualifiedFolderID = Self.kinoPubFolderID(folderId) else {
      throw LibraryError.invalidFolderID(folderId)
    }
    return try await toggleBookmark(itemId: contentID, folderId: qualifiedFolderID)
  }

  func setBookmark(itemId: Int, folderId: Int, isOn: Bool) async throws {
    guard let contentID = Self.kinoPubContentID(itemId) else {
      throw LibraryError.invalidContentID(itemId)
    }
    guard let qualifiedFolderID = Self.kinoPubFolderID(folderId) else {
      throw LibraryError.invalidFolderID(folderId)
    }
    try await setBookmark(itemId: contentID, folderId: qualifiedFolderID, isOn: isOn)
  }

  func toggleWatchlist(itemId: Int) async throws -> Bool {
    guard let contentID = Self.kinoPubContentID(itemId) else {
      throw LibraryError.invalidContentID(itemId)
    }
    return try await toggleWatchlist(itemId: contentID)
  }

  func setWatchlist(itemId: Int, value: Bool) async throws {
    guard let contentID = Self.kinoPubContentID(itemId) else {
      throw LibraryError.invalidContentID(itemId)
    }
    try await setWatchlist(itemId: contentID, value: value)
  }

  func setMovieWatched(itemId: Int, value: Bool) async throws {
    guard let contentID = Self.kinoPubContentID(itemId) else {
      throw LibraryError.invalidContentID(itemId)
    }
    try await setMovieWatched(itemId: contentID, value: value)
  }

  func recordPlaybackFinished(itemId: Int, episodeId: Int?) {
    guard let contentID = Self.kinoPubContentID(itemId) else { return }
    let qualifiedEpisodeID = episodeId.flatMap(Self.kinoPubEpisodeID)
    guard episodeId == nil || qualifiedEpisodeID != nil else { return }
    recordPlaybackFinished(itemId: contentID, episodeId: qualifiedEpisodeID)
  }

  func toggleEpisodeWatched(
    itemId: Int, episodeId: Int, video: Int, season: Int
  ) async throws -> Bool {
    guard let contentID = Self.kinoPubContentID(itemId) else {
      throw LibraryError.invalidContentID(itemId)
    }
    guard let qualifiedEpisodeID = Self.kinoPubEpisodeID(episodeId) else {
      throw LibraryError.invalidEpisodeID(episodeId)
    }
    return try await toggleEpisodeWatched(
      itemId: contentID, episodeId: qualifiedEpisodeID, video: video, season: season)
  }

  func setEpisodeWatched(
    itemId: Int, episodeId: Int, video: Int, season: Int, value: Bool
  ) async throws {
    guard let contentID = Self.kinoPubContentID(itemId) else {
      throw LibraryError.invalidContentID(itemId)
    }
    guard let qualifiedEpisodeID = Self.kinoPubEpisodeID(episodeId) else {
      throw LibraryError.invalidEpisodeID(episodeId)
    }
    try await setEpisodeWatched(
      itemId: contentID,
      episodeId: qualifiedEpisodeID,
      video: video,
      season: season,
      value: value)
  }

  func vote(itemId: Int, up: Bool) async throws -> ContentVoteResult {
    guard let contentID = Self.kinoPubContentID(itemId) else {
      throw LibraryError.invalidContentID(itemId)
    }
    return try await vote(itemId: contentID, up: up)
  }

  func seedIfAbsent(itemId: Int, folderIds: [Int], inWatchlist: Bool) async {
    guard let contentID = Self.kinoPubContentID(itemId) else { return }
    let qualifiedFolderIDs = folderIds.compactMap(Self.kinoPubFolderID)
    guard qualifiedFolderIDs.count == folderIds.count else { return }
    await seedIfAbsent(
      itemId: contentID,
      folderIds: qualifiedFolderIDs,
      inWatchlist: inWatchlist)
  }

  func reconcileBookmarkMembership(itemId: Int, folderIds: [Int]) async {
    guard let contentID = Self.kinoPubContentID(itemId) else { return }
    let qualifiedFolderIDs = folderIds.compactMap(Self.kinoPubFolderID)
    guard qualifiedFolderIDs.count == folderIds.count else { return }
    await reconcileBookmarkMembership(itemId: contentID, folderIds: qualifiedFolderIDs)
  }

  func reconcileBookmarkFolder(folderId: Int, itemIds: [Int]) async {
    let contentIDs = itemIds.compactMap(Self.kinoPubContentID)
    guard contentIDs.count == itemIds.count,
          let qualifiedFolderID = Self.kinoPubFolderID(folderId)
    else { return }
    await reconcileBookmarkFolder(folderId: qualifiedFolderID, itemIds: contentIDs)
  }

  func reconcileWatched(
    movieItemId: Int, serverMovieWatched: Bool?, episodes: [(id: Int, watched: Bool)]
  ) async {
    guard let contentID = Self.kinoPubContentID(movieItemId) else { return }
    let qualifiedEpisodes = episodes.compactMap { episode -> (id: EpisodeID, watched: Bool)? in
      guard let episodeID = Self.kinoPubEpisodeID(episode.id) else { return nil }
      return (episodeID, episode.watched)
    }
    guard qualifiedEpisodes.count == episodes.count else { return }
    await reconcileWatched(
      movieItemId: contentID,
      serverMovieWatched: serverMovieWatched,
      episodes: qualifiedEpisodes)
  }

  func loadBookmarkFoldersIfNeeded() async {
    await loadBookmarkFoldersIfNeeded(providerID: .kinoPub)
  }

  func reloadBookmarkFolders() async {
    await reloadBookmarkFolders(providerID: .kinoPub)
  }

  func createBookmarkFolder(title: String) async throws -> Int {
    let folderID = try await createBookmarkFolder(title: title, providerID: .kinoPub)
    guard let numericID = folderID.integerValue else {
      throw LibraryError.invalidFolderID(0)
    }
    return numericID
  }

  func removeBookmarkFolder(id: Int) async throws {
    guard let folderID = Self.kinoPubFolderID(id) else {
      throw LibraryError.invalidFolderID(id)
    }
    try await removeBookmarkFolder(id: folderID)
  }

  func renameBookmarkFolder(id: Int, title: String, itemIds: [Int]) async throws -> Int {
    let contentIDs = itemIds.compactMap(Self.kinoPubContentID)
    guard contentIDs.count == itemIds.count else {
      throw LibraryError.invalidContentID(itemIds.first { Self.kinoPubContentID($0) == nil } ?? 0)
    }
    guard let folderID = Self.kinoPubFolderID(id) else {
      throw LibraryError.invalidFolderID(id)
    }
    let replacementID = try await renameBookmarkFolder(
      id: folderID,
      title: title,
      itemIds: contentIDs)
    guard let numericID = replacementID.integerValue else {
      throw LibraryError.invalidFolderID(0)
    }
    return numericID
  }

  func audioPreference(itemId: Int) -> LibraryRepository.AudioPreference? {
    Self.kinoPubContentID(itemId).flatMap { audioPreference(itemId: $0) }
  }

  func setAudioPreference(itemId: Int, _ preference: LibraryRepository.AudioPreference) async {
    guard let contentID = Self.kinoPubContentID(itemId) else { return }
    await setAudioPreference(itemId: contentID, preference)
  }

  func subtitlePreference(itemId: Int) -> LibraryRepository.SubtitlePreference? {
    Self.kinoPubContentID(itemId).flatMap { subtitlePreference(itemId: $0) }
  }

  func setSubtitlePreference(itemId: Int, _ preference: LibraryRepository.SubtitlePreference) async {
    guard let contentID = Self.kinoPubContentID(itemId) else { return }
    await setSubtitlePreference(itemId: contentID, preference)
  }

  func userVote(itemId: Int) -> Bool? {
    Self.kinoPubContentID(itemId).flatMap { userVote(itemId: $0) }
  }

  func downloadStatus(itemId: ContentID, video: Int?, season: Int?) -> DownloadStatus {
    guard itemId.provider == .kinoPub, let numericID = itemId.integerValue else { return .none }
    return downloadStatus(itemId: numericID, video: video, season: season)
  }

  func isDownloadedAny(itemId: ContentID) -> Bool {
    guard itemId.provider == .kinoPub, let numericID = itemId.integerValue else { return false }
    return isDownloadedAny(itemId: numericID)
  }

  func isDownloadingAny(itemId: ContentID) -> Bool {
    guard itemId.provider == .kinoPub, let numericID = itemId.integerValue else { return false }
    return isDownloadingAny(itemId: numericID)
  }
}

