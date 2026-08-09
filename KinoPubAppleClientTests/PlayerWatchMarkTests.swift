import XCTest
import KinoPubBackend
import KinoPubKit
@testable import KinoPub

@MainActor
final class PlayerWatchMarkTests: XCTestCase {
  func testWatchMarksAreSerializedAndCoalescedWithoutMovingBackward() async {
    let database = DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: [])
    let service = ControlledUserActionsService()
    let manager = PlayerManager(
      playItem: PlayerTestItem(id: 100, metadata: WatchingMetadata(id: 42, video: 3, season: 2)),
      watchMode: .trailer,
      downloadedFilesDatabase: database,
      actionsService: service,
      contentService: VideoContentServiceMock(),
      localProgressStore: LocalWatchProgressStore(inMemoryWith: Date.init),
      libraryState: makePreviewLibrary(database: database, actionsService: service),
      preferences: InMemoryUserPreferences(),
      fileMetadata: InMemoryFileMetadataReader(),
      playbackActivity: NoopPlaybackActivityCoordinator(),
      remoteCommands: NoopPlayerRemoteCommands(),
      notificationCenter: NotificationCenter()
    )
    
    manager.saveWatchMark(time: 10)
    await service.waitForCallCount(1)
    
    // These arrive while the first request is blocked. The queue must retain only the newest
    // position for the same media identity and reject the delayed lower value.
    manager.saveWatchMark(time: 20)
    manager.saveWatchMark(time: 15)
    manager.saveWatchMark(time: 30)
    
    await service.releaseFirstCall()
    await service.waitForCallCount(2)
    
    let calls = await service.recordedCalls()
    XCTAssertEqual(calls.map(\.time), [10, 30])
    XCTAssertEqual(calls.map(\.id), [42, 42])
    XCTAssertEqual(calls.map(\.video), [3, 3])
    XCTAssertEqual(calls.map(\.season), [2, 2])
  }
  /// Builds an isolated `LibraryViewState` for the player test (in-memory repository, no
  /// production state).
  private func makePreviewLibrary(
    database: DownloadedFilesDatabase<DownloadMeta>,
    actionsService: UserActionsService
  ) -> LibraryViewState {
    let manager = DownloadManager<DownloadMeta>(
      fileSaver: InMemoryFileSaver(), database: database)
    let repository = LibraryRepository(actionsService: actionsService, persistenceFileURL: nil)
    return LibraryViewState(
      repository: repository,
      downloadManager: manager,
      downloadedFilesDatabase: database,
      progressStore: LocalWatchProgressStore(inMemoryWith: Date.init),
      fileMetadata: InMemoryFileMetadataReader())
  }
}

private struct PlayerTestItem: PlayableItem {
  let id: Int
  let files: [FileInfo] = []
  let trailer: Trailer? = nil
  let metadata: WatchingMetadata
}

private actor ControlledUserActionsService: UserActionsService {
  struct Call: Equatable {
    let id: Int
    let time: Int
    let video: Int?
    let season: Int?
  }
  
  private var calls: [Call] = []
  private var firstCallContinuation: CheckedContinuation<Void, Never>?
  
  func markWatch(id: Int, time: Int, video: Int?, season: Int?) async throws {
    calls.append(Call(id: id, time: time, video: video, season: season))
    if calls.count == 1 {
      await withCheckedContinuation { continuation in
        firstCallContinuation = continuation
      }
    }
  }
  
  func waitForCallCount(_ count: Int) async {
    while calls.count < count {
      await Task.yield()
    }
  }
  
  func releaseFirstCall() {
    firstCallContinuation?.resume()
    firstCallContinuation = nil
  }
  
  func recordedCalls() -> [Call] { calls }
  
  func toggleWatching(id: Int, video: Int?, season: Int?) async throws {}
  func toggleWatchlist(id: Int) async throws {}
  func toggleBookmark(itemId: Int, folderId: Int) async throws {}
  func fetchBookmarks() async throws -> [Bookmark] { [] }
  func createBookmarkFolder(title: String) async throws -> Int { 1 }
  func removeBookmarkFolder(id: Int) async throws {}
  func foldersContaining(itemId: Int) async throws -> [Int] { [] }
  func fetchWatchMark(id: Int, video: Int?, season: Int?) async throws -> WatchData { throw PlayerTestError.notImplemented }
  func vote(id: Int, like: Int) async throws -> VoteData { throw PlayerTestError.notImplemented }
  func clearHistory(forMedia id: Int) async throws {}
  func clearHistory(forSeason id: Int) async throws {}
  func clearHistory(forItem id: Int) async throws {}
}

private enum PlayerTestError: Error {
  case notImplemented
}
