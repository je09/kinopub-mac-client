import XCTest
import Combine
import KinoPubBackend
import KinoPubDomain
import KinoPubKit
@testable import KinoPub

/// Phase 4 gate tests for the library command journal, actor-owned persistence, and account
/// partitioning. A deterministic scripted service stands in for the network so every scenario
/// (success, failure, cancellation, blocking, offline queue) is reproducible without real I/O.
@MainActor
final class LibraryRepositoryTests: XCTestCase {
  private lazy var directory: URL = {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("LibraryRepositoryTests-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }()

  // MARK: - Helpers

  private func makeState(
    actionsService: UserActionsService,
    fileURL: URL? = nil
  ) -> (repository: LibraryRepository, viewState: LibraryViewState) {
    let manager = DownloadManager<DownloadMeta>(
      fileSaver: InMemoryFileSaver(), database: DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: []))
    let adapter = KinoPubLibraryAdapter(actionsService: actionsService)
    let repository = LibraryRepository(
      synchronizer: adapter,
      persistenceFileURL: fileURL)
    let viewState = LibraryViewState(
      repository: repository,
      folderSession: adapter,
      downloadManager: manager,
      downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: []),
      fileMetadata: InMemoryFileMetadataReader())
    return (repository, viewState)
  }

  /// Wait until `condition` holds, pumping the main run loop so the repository's async snapshot
  /// delivery to the @MainActor mirror lands.
  private func waitUntil(
    _ description: String = "condition",
    timeout: TimeInterval = 2,
    _ condition: @escaping () async -> Bool
  ) async {
    let deadline = Date().addingTimeInterval(timeout)
    var satisfied = await condition()
    while !satisfied && Date() < deadline {
      await Task.yield()
      try? await Task.sleep(nanoseconds: 1_000_000)
      satisfied = await condition()
    }
    XCTAssertTrue(satisfied, "Timed out waiting for \(description)")
  }

  // MARK: - Optimistic apply + rollback on failure

  func testBookmarkAppliesOptimisticallyAndRollsBackOnFailure() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    await view.seedIfAbsent(itemId: 42, folderIds: [], inWatchlist: false)
    await waitUntil("seed reflected") { view.isBookmarked(itemId: 42, folderId: 7) == false }

    await service.setBehavior(.fail(TestError.boom))

    do {
      try await view.setBookmark(itemId: 42, folderId: 7, isOn: true)
      XCTFail("Expected failure to surface")
    } catch TestError.boom {
      // expected
    } catch {
      XCTFail("Unexpected error: \(error)")
    }

    // Rolled back to the pre-intent state.
    await waitUntil("rollback applied") { view.isBookmarked(itemId: 42, folderId: 7) == false }
    let calls = await service.calls()
    XCTAssertEqual(calls, [.bookmark(itemId: 42, folderId: 7)])
  }

  func testWatchlistRollsBackOnFailureAndKeepsPriorValue() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    await view.seedIfAbsent(itemId: 42, folderIds: [], inWatchlist: true)
    await waitUntil("seed reflected") { view.inWatchlist(itemId: 42) == true }

    await service.setBehavior(.fail(TestError.boom))
    do {
      try await view.setWatchlist(itemId: 42, value: false)
      XCTFail("Expected failure to surface")
    } catch TestError.boom {
      // expected
    } catch {
      XCTFail("Unexpected error: \(error)")
    }
    await waitUntil("rollback applied") { view.inWatchlist(itemId: 42) == true }
  }

  // MARK: - Serialization per (item, kind): in-order sends

  func testRapidTogglesAreSerializedAndSentInOrder() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    await view.seedIfAbsent(itemId: 42, folderIds: [], inWatchlist: false)
    await waitUntil("seed reflected") { view.isBookmarked(itemId: 42, folderId: 7) == false }

    // Block the first send so the second queues behind it.
    await service.setBehavior(.block)
    let first = Task { try await view.setBookmark(itemId: 42, folderId: 7, isOn: true) }
    await service.waitForSubmissionCount(1)
    let second = Task { try await view.setBookmark(itemId: 42, folderId: 7, isOn: false) }
    // Optimistic state already reflects both intents even though the first send is still blocked.
    await waitUntil("second intent applied") { view.isBookmarked(itemId: 42, folderId: 7) == false }

    await service.releaseBlocked()
    _ = await first.result
    _ = await second.result

    let calls = await service.calls()
    XCTAssertEqual(calls.filter { if case .bookmark = $0 { return true } else { return false } }.count, 2)
    // Final authoritative state matches the last intent.
    let serverState = await service.serverBookmarkState(itemId: 42, folderId: 7)
    XCTAssertEqual(serverState, false)
  }

  func testConcurrentIntentsAcrossItemsDoNotInterleave() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    for item in 1...10 {
      await view.seedIfAbsent(itemId: item, folderIds: [], inWatchlist: false)
    }
    await waitUntil("seeds reflected") { view.isBookmarked(itemId: 10, folderId: 1) == false }

    await service.setBehavior(.block)
    var tasks: [Task<Void, Never>] = []
    for item in 1...10 {
      tasks.append(Task { try? await view.setBookmark(itemId: item, folderId: 1, isOn: true) })
    }
    await service.waitForSubmissionCount(10)
    await service.releaseBlocked()
    for task in tasks { await task.value }

    let calls = await service.calls()
    XCTAssertEqual(calls.count, 10)
    for item in 1...10 {
      let serverState = await service.serverBookmarkState(itemId: item, folderId: 1)
      XCTAssertEqual(serverState, true)
    }
  }

  // MARK: - Coalescing of redundant queued intents

  func testIdenticalQueuedIntentIsCoalescedWhileFirstIsInFlight() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    await view.seedIfAbsent(itemId: 42, folderIds: [], inWatchlist: false)
    await waitUntil("seed reflected") { view.isBookmarked(itemId: 42, folderId: 7) == false }

    await service.setBehavior(.block)
    let first = Task { try await view.setBookmark(itemId: 42, folderId: 7, isOn: true) }
    await service.waitForSubmissionCount(1)
    // Same end state while the first send is still blocked: the second shares its outcome and
    // must not resolve early as a false success.
    let second = Task { try await view.setBookmark(itemId: 42, folderId: 7, isOn: true) }

    await service.releaseBlocked()
    _ = await first.result
    _ = await second.result

    let calls = await service.calls()
    XCTAssertEqual(calls.filter { if case .bookmark = $0 { return true } else { return false } }.count, 1)
    let serverState = await service.serverBookmarkState(itemId: 42, folderId: 7)
    XCTAssertEqual(serverState, true)
  }

  // MARK: - Rollback suppression when a newer command supersedes

  func testFailedCommandRollsBackAndCancelsDependentQueuedCommand() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    await view.seedIfAbsent(itemId: 42, folderIds: [], inWatchlist: false)
    await waitUntil("seed reflected") { view.isBookmarked(itemId: 42, folderId: 7) == false }

    // The first send blocks, then fails; before it settles the user toggles back. Because the
    // endpoint is a blind toggle, the queued command depends on the first having committed. It is
    // cancelled and local state returns to the pre-command server truth.
    await service.setBehavior(.blockThenFailOnce)
    let first = Task { try await view.setBookmark(itemId: 42, folderId: 7, isOn: true) }
    await service.waitForSubmissionCount(1)
    let second = Task { try await view.setBookmark(itemId: 42, folderId: 7, isOn: false) }
    await waitUntil("newer intent applied") { view.isBookmarked(itemId: 42, folderId: 7) == false }

    await service.releaseBlocked()
    do {
      _ = try await first.result.get()
      XCTFail("Expected the first call to fail")
    } catch TestError.boom {
      // expected
    } catch {
      XCTFail("Unexpected error: \(error)")
    }
    do {
      _ = try await second.result.get()
      XCTFail("Expected the dependent command to fail with the first")
    } catch TestError.boom {
      // expected
    } catch {
      XCTFail("Unexpected dependent error: \(error)")
    }

    await waitUntil("rolled back to confirmed state") {
      view.isBookmarked(itemId: 42, folderId: 7) == false
    }
    let calls = await service.calls()
    XCTAssertEqual(calls.count, 1)
  }

  func testCoalescedCallerReceivesSharedFailureAndRollback() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    await view.seedIfAbsent(itemId: 42, folderIds: [], inWatchlist: false)
    await waitUntil("seed reflected") { !view.isBookmarked(itemId: 42, folderId: 7) }

    await service.setBehavior(.blockThenFailOnce)
    let first = Task { try await view.setBookmark(itemId: 42, folderId: 7, isOn: true) }
    await service.waitForSubmissionCount(1)
    let duplicate = Task { try await view.setBookmark(itemId: 42, folderId: 7, isOn: true) }
    await service.releaseBlocked()

    for result in [await first.result, await duplicate.result] {
      do {
        _ = try result.get()
        XCTFail("Expected shared failure")
      } catch TestError.boom {
        // expected
      } catch {
        XCTFail("Unexpected error: \(error)")
      }
    }
    await waitUntil("shared rollback") { !view.isBookmarked(itemId: 42, folderId: 7) }
    let calls = await service.calls()
    XCTAssertEqual(calls.count, 1)
  }

  // MARK: - Cancellation

  func testCancellationRollsBackOptimisticState() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    await view.seedIfAbsent(itemId: 42, folderIds: [], inWatchlist: false)
    await waitUntil("seed reflected") { view.isBookmarked(itemId: 42, folderId: 7) == false }

    await service.setBehavior(.cancel)
    do {
      try await view.setBookmark(itemId: 42, folderId: 7, isOn: true)
      XCTFail("Expected cancellation to surface")
    } catch is CancellationError {
      // expected
    } catch {
      XCTFail("Unexpected error: \(error)")
    }
    await waitUntil("rollback applied") { view.isBookmarked(itemId: 42, folderId: 7) == false }
  }

  func testCancellationAfterRemoteCommitReconcilesFromAuthoritativeMembership() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    await view.seedIfAbsent(itemId: 42, folderIds: [], inWatchlist: false)
    await service.setBehavior(.commitThenCancel)

    do {
      try await view.setBookmark(itemId: 42, folderId: 7, isOn: true)
      XCTFail("Expected cancellation")
    } catch is CancellationError {
      // The client cannot know the server committed before cancellation surfaced.
    } catch {
      XCTFail("Unexpected error: \(error)")
    }
    await waitUntil("client rollback") { !view.isBookmarked(itemId: 42, folderId: 7) }
    let committedServerState = await service.serverBookmarkState(itemId: 42, folderId: 7)
    XCTAssertEqual(committedServerState, true)

    // The next authoritative membership fetch converges the shared Search/detail state.
    await view.reconcileBookmarkMembership(itemId: 42, folderIds: [7])
    await waitUntil("authoritative reconciliation") {
      view.isBookmarked(itemId: 42, folderId: 7)
    }
  }

  func testOfflineFailureRollsBackAndExplicitRetryConverges() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    await view.seedIfAbsent(itemId: 42, folderIds: [], inWatchlist: false)
    await service.setBehavior(.fail(URLError(.notConnectedToInternet)))

    do {
      try await view.setBookmark(itemId: 42, folderId: 7, isOn: true)
      XCTFail("Expected offline failure")
    } catch {
      XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet)
    }
    await waitUntil("offline rollback") { !view.isBookmarked(itemId: 42, folderId: 7) }

    await service.setBehavior(.succeed)
    try? await view.setBookmark(itemId: 42, folderId: 7, isOn: true)
    await waitUntil("retry converged") { view.isBookmarked(itemId: 42, folderId: 7) }
    let serverState = await service.serverBookmarkState(itemId: 42, folderId: 7)
    XCTAssertEqual(serverState, true)
  }

  func testDomainLibraryCapabilitiesReadAndMutateState() async throws {
    let service = ScriptedUserActionsService()
    let (repository, _) = makeState(actionsService: service)
    let contentID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 42))
    let folderID = try XCTUnwrap(BookmarkFolderID(provider: .kinoPub, integerValue: 7))
    await repository.seedIfAbsent(itemId: contentID, folderIds: [folderID], inWatchlist: false)

    let initial = await repository.state(for: contentID)
    try await repository.apply(
      .bookmark(folderID: folderID, isOn: false),
      to: contentID)

    let final = await repository.state(for: contentID)
    let calls = await service.calls()
    XCTAssertEqual(initial.bookmarkFolderIDs, [folderID])
    XCTAssertFalse(final.bookmarkFolderIDs.contains(folderID))
    XCTAssertEqual(calls, [.bookmark(itemId: 42, folderId: 7)])
  }

  func testMembershipAdapterIsLocalFirstForOtherProviders() async throws {
    let service = ScriptedUserActionsService()
    let adapter = KinoPubLibraryAdapter(actionsService: service)
    let contentID = try XCTUnwrap(ContentID(provider: .anime365, integerValue: 42))

    // Local-first: unsupported providers yield an empty membership instead of failing the UI.
    let membership = try await adapter.membership(for: contentID)
    XCTAssertTrue(membership.folders.isEmpty)
    XCTAssertTrue(membership.folderIDs.isEmpty)
    let calls = await service.calls()
    XCTAssertTrue(calls.isEmpty)
  }

  func testLocalOnlyFolderMembershipPersistsAndSurvivesRelaunch() async throws {
    // Anime365 items bookmarked into the shared (kino.pub) folder session must commit locally
    // (the sync no-ops) and survive a relaunch via the persisted file.
    let service = ScriptedUserActionsService()
    let fileURL = directory.appendingPathComponent("local-first-bookmark.json")
    let first = makeState(actionsService: service, fileURL: fileURL)
    let anime365ID = try XCTUnwrap(ContentID(provider: .anime365, integerValue: 1226))
    let folderID = try XCTUnwrap(BookmarkFolderID(provider: .kinoPub, integerValue: 2816983))

    try await first.viewState.setBookmark(itemId: anime365ID, folderId: folderID, isOn: true)
    XCTAssertTrue(first.viewState.isBookmarked(itemId: anime365ID, folderId: folderID))
    try await first.viewState.reloadBookmarkFolders()
    XCTAssertTrue(first.viewState.isBookmarked(itemId: anime365ID, folderId: folderID), "survives the reload")

    // Relaunch: a fresh repository reads the same file; the snapshot mirror arrives async.
    let second = makeState(actionsService: ScriptedUserActionsService(), fileURL: fileURL)
    await second.viewState.reloadBookmarkFolders()
    await waitUntil("bookmark survives relaunch") {
      second.viewState.isBookmarked(itemId: anime365ID, folderId: folderID)
    }
    XCTAssertEqual(second.viewState.localItemIDs(in: folderID), [anime365ID])
  }

  // MARK: - Persistence: relaunch, corruption recovery, account partitioning

  func testProviderQualifiedStateDoesNotCollide() async throws {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    let kinoPubID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 42))
    let anime365ID = try XCTUnwrap(ContentID(provider: .anime365, integerValue: 42))
    let kinoPubFolderID = try XCTUnwrap(BookmarkFolderID(provider: .kinoPub, integerValue: 7))
    let anime365FolderID = try XCTUnwrap(BookmarkFolderID(provider: .anime365, integerValue: 8))

    await view.seedIfAbsent(itemId: kinoPubID, folderIds: [kinoPubFolderID], inWatchlist: true)
    await view.seedIfAbsent(itemId: anime365ID, folderIds: [anime365FolderID], inWatchlist: false)
    await waitUntil("provider states reflected") {
      view.isBookmarked(itemId: kinoPubID, folderId: kinoPubFolderID)
        && view.isBookmarked(itemId: anime365ID, folderId: anime365FolderID)
    }

    XCTAssertEqual(view.inWatchlist(itemId: kinoPubID), true)
    XCTAssertEqual(view.inWatchlist(itemId: anime365ID), false)
    XCTAssertFalse(view.isBookmarked(itemId: kinoPubID, folderId: anime365FolderID))
    XCTAssertFalse(view.isBookmarked(itemId: anime365ID, folderId: kinoPubFolderID))

    let kinoPubEpisodeID = try XCTUnwrap(EpisodeID(provider: .kinoPub, integerValue: 9))
    let anime365EpisodeID = try XCTUnwrap(EpisodeID(provider: .anime365, integerValue: 9))
    view.recordPlaybackFinished(itemId: kinoPubID, episodeId: kinoPubEpisodeID)
    XCTAssertTrue(view.episodeWatched(episodeId: kinoPubEpisodeID, serverWatched: false))
    XCTAssertFalse(view.episodeWatched(episodeId: anime365EpisodeID, serverWatched: false))
  }

  func testLegacyPersistenceQualifiesNumericKeys() async throws {
    let service = ScriptedUserActionsService()
    let fileURL = directory.appendingPathComponent("legacy-library.json")
    let legacy = Data(#"{"schemaVersion":2,"records":{"42":{"bookmarkFolderIds":[7],"inWatchlist":true}},"movieWatched":{"42":true},"episodeWatched":{"9":true},"audioPreferences":{},"subtitlePreferences":{},"userVotes":{}}"#.utf8)
    try legacy.write(to: fileURL)
    let (_, view) = makeState(actionsService: service, fileURL: fileURL)
    let contentID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 42))
    let folderID = try XCTUnwrap(BookmarkFolderID(provider: .kinoPub, integerValue: 7))

    await waitUntil("legacy state loaded") {
      view.isBookmarked(itemId: contentID, folderId: folderID)
    }

    XCTAssertEqual(view.inWatchlist(itemId: contentID), true)
    XCTAssertTrue(view.movieWatched(itemId: contentID, serverWatched: false))
    let episodeID = try XCTUnwrap(EpisodeID(provider: .kinoPub, integerValue: 9))
    XCTAssertTrue(view.episodeWatched(episodeId: episodeID, serverWatched: false))
    await view.setAudioPreference(
      itemId: contentID,
      .init(displayName: "Original", languageTag: nil, index: 0))
    let migrated = try JSONSerialization.jsonObject(with: Data(contentsOf: fileURL)) as? [String: Any]
    XCTAssertEqual(migrated?["schemaVersion"] as? Int, 4)
  }

  func testSchemaV3QualifiesFolderIDs() async throws {
    let service = ScriptedUserActionsService()
    let fileURL = directory.appendingPathComponent("schema-v3-library.json")
    let contentID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 42))
    let legacy = LegacyV3LibraryFixture(
      schemaVersion: 3,
      records: [contentID: LegacyV3RecordFixture(bookmarkFolderIds: [7], inWatchlist: true)],
      movieWatched: [:],
      episodeWatched: [:],
      audioPreferences: [:],
      subtitlePreferences: [:],
      userVotes: [:])
    try JSONEncoder().encode(legacy).write(to: fileURL)
    let (_, view) = makeState(actionsService: service, fileURL: fileURL)
    let folderID = try XCTUnwrap(BookmarkFolderID(provider: .kinoPub, integerValue: 7))

    await waitUntil("schema v3 folder loaded") {
      view.isBookmarked(itemId: contentID, folderId: folderID)
    }
    await view.setAudioPreference(
      itemId: contentID,
      .init(displayName: "Original", languageTag: nil, index: 0))
    let migrated = try JSONSerialization.jsonObject(with: Data(contentsOf: fileURL)) as? [String: Any]

    XCTAssertEqual(migrated?["schemaVersion"] as? Int, 4)
  }

  func testStatePersistsAcrossRepositoryInstances() async {
    let service = ScriptedUserActionsService()
    let fileURL = directory.appendingPathComponent("library.json")
    let (_, view) = makeState(actionsService: service, fileURL: fileURL)
    await view.seedIfAbsent(itemId: 42, folderIds: [7], inWatchlist: true)
    try? await view.setMovieWatched(itemId: 42, value: true)
    try? await view.setBookmark(itemId: 43, folderId: 8, isOn: true)
    await view.setAudioPreference(itemId: 42, .init(displayName: "Original", languageTag: "ru", index: 0))

    // "Relaunch": a brand-new repository over the same file.
    let (_, reloaded) = makeState(actionsService: service, fileURL: fileURL)
    await waitUntil("records restored") { reloaded.isBookmarked(itemId: 42, folderId: 7) && reloaded.isBookmarked(itemId: 43, folderId: 8) }
    XCTAssertEqual(reloaded.inWatchlist(itemId: 42), true)
    XCTAssertTrue(reloaded.movieWatched(itemId: 42, serverWatched: false))
    XCTAssertEqual(reloaded.audioPreference(itemId: 42)?.displayName, "Original")
  }

  func testCorruptPrimaryFileRecoversFromBackup() async {
    let service = ScriptedUserActionsService()
    let fileURL = directory.appendingPathComponent("library.json")
    let (_, view) = makeState(actionsService: service, fileURL: fileURL)
    await view.seedIfAbsent(itemId: 42, folderIds: [7], inWatchlist: false)
    try? await view.setBookmark(itemId: 42, folderId: 7, isOn: true)
    await waitUntil("saved") { view.isBookmarked(itemId: 42, folderId: 7) }

    // Corrupt the primary, keep the backup intact (a torn/corrupt write scenario).
    try? Data("not-json{".utf8).write(to: fileURL)
    XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.appendingPathExtension("bak").path))

    let (_, recovered) = makeState(actionsService: service, fileURL: fileURL)
    await waitUntil("recovered from backup") { recovered.isBookmarked(itemId: 42, folderId: 7) }
  }

  func testCorruptPrimaryAndBackupStartFreshWithoutCrashing() async {
    let service = ScriptedUserActionsService()
    let fileURL = directory.appendingPathComponent("library.json")
    try? Data("garbage".utf8).write(to: fileURL)
    try? Data("more-garbage".utf8).write(to: fileURL.appendingPathExtension("bak"))

    let (_, view) = makeState(actionsService: service, fileURL: fileURL)
    await waitUntil("fresh state usable") { view.isBookmarked(itemId: 1, folderId: 1) == false }
    try? await view.setBookmark(itemId: 5, folderId: 3, isOn: true)
    await waitUntil("writes work after recovery") { view.isBookmarked(itemId: 5, folderId: 3) }
  }

  func testFuturePersistenceVersionStartsFreshWithoutCrashing() async {
    let service = ScriptedUserActionsService()
    let fileURL = directory.appendingPathComponent("library.json")
    let future = """
      {"schemaVersion":99,"records":{},"movieWatched":{},"episodeWatched":{},
       "audioPreferences":{},"subtitlePreferences":{},"userVotes":{}}
      """
    try? Data(future.utf8).write(to: fileURL)

    let (_, view) = makeState(actionsService: service, fileURL: fileURL)
    await waitUntil("future schema recovered") {
      !view.isBookmarked(itemId: 42, folderId: 7)
    }
    try? await view.setBookmark(itemId: 42, folderId: 7, isOn: true)
    await waitUntil("fresh state remains writable") {
      view.isBookmarked(itemId: 42, folderId: 7)
    }
  }

  func testStateIsPartitionedByAccountAndSwitchedAtomically() async {
    let service = ScriptedUserActionsService()
    let fileURL = directory.appendingPathComponent("library.json")
    let (repository, view) = makeState(actionsService: service, fileURL: fileURL)

    // Account A bookmarks item 42.
    await repository.activate(accountKey: "account-a")
    await view.seedIfAbsent(itemId: 42, folderIds: [7], inWatchlist: true)
    try? await view.setBookmark(itemId: 42, folderId: 7, isOn: true)
    await waitUntil("account A state") { view.isBookmarked(itemId: 42, folderId: 7) }

    // Account B starts clean — no leakage from A.
    await repository.activate(accountKey: "account-b")
    await waitUntil("account B clean") { view.isBookmarked(itemId: 42, folderId: 7) == false }
    XCTAssertNil(view.inWatchlist(itemId: 42))

    // Back to A restores its partition.
    await repository.activate(accountKey: "account-a")
    await waitUntil("account A restored") { view.isBookmarked(itemId: 42, folderId: 7) }

    // Logout switches to the anonymous (empty) partition.
    await repository.deactivate()
    await waitUntil("logout clears") { view.isBookmarked(itemId: 42, folderId: 7) == false }
  }

  func testAccountSwitchCancelsInFlightMutationAndIgnoresLateCompletion() async {
    let service = ScriptedUserActionsService()
    let fileURL = directory.appendingPathComponent("library.json")
    let (repository, view) = makeState(actionsService: service, fileURL: fileURL)
    await repository.activate(accountKey: "account-a")
    await view.seedIfAbsent(itemId: 42, folderIds: [], inWatchlist: false)

    await service.setBehavior(.block)
    let mutation = Task { try await view.setBookmark(itemId: 42, folderId: 7, isOn: true) }
    await service.waitForSubmissionCount(1)
    await repository.activate(accountKey: "account-b")

    do {
      _ = try await mutation.result.get()
      XCTFail("Expected account switch cancellation")
    } catch is CancellationError {
      // expected
    } catch {
      XCTFail("Unexpected error: \(error)")
    }
    await waitUntil("account B remains clean") {
      !view.isBookmarked(itemId: 42, folderId: 7)
    }

    // Simulate a server implementation that ignores task cancellation and completes late.
    await service.releaseBlocked()
    for _ in 0..<20 { await Task.yield() }
    XCTAssertFalse(view.isBookmarked(itemId: 42, folderId: 7))

    await repository.activate(accountKey: "account-a")
    await waitUntil("account A persisted confirmed state only") {
      !view.isBookmarked(itemId: 42, folderId: 7)
    }
  }

  // MARK: - Reconciliation (stale remote data, in-flight toggles)

  func testSharedMembershipProjectionKeepsSearchAndDetailStateIdentical() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    var searchProjection = Set<Int>()
    let observation = view.bookmarkFolderIdsPublisher(itemId: 42)
      .sink { searchProjection = $0 }

    await view.reconcileBookmarkMembership(itemId: 42, folderIds: [7])
    await waitUntil("both projections show membership") {
      view.isBookmarked(itemId: 42, folderId: 7) && searchProjection.contains(7)
    }

    try? await view.setBookmark(itemId: 42, folderId: 7, isOn: false)
    await waitUntil("both projections remove membership") {
      !view.isBookmarked(itemId: 42, folderId: 7) && !searchProjection.contains(7)
    }
    withExtendedLifetime(observation) {}
  }

  func testSeedDoesNotClobberOptimisticEdits() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    // User toggles a bookmark before any server data arrives.
    try? await view.setBookmark(itemId: 42, folderId: 7, isOn: true)
    await waitUntil("optimistic") { view.isBookmarked(itemId: 42, folderId: 7) }

    // Late/stale server seed must not wipe the optimistic edit.
    await view.seedIfAbsent(itemId: 42, folderIds: [], inWatchlist: false)
    XCTAssertTrue(view.isBookmarked(itemId: 42, folderId: 7))
  }

  func testReconcileKeepsStillInFlightOverrideAndDropsConfirmedOne() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    // Server says episode 9 is unwatched; user optimistically marks it watched.
    try? await view.setEpisodeWatched(itemId: 42, episodeId: 9, video: 1, season: 2, value: true)
    await waitUntil("override") { view.episodeWatched(episodeId: 9, serverWatched: false) }

    // Stale server data still says unwatched (the toggle is in flight) — keep the override.
    await view.reconcileWatched(movieItemId: 42, serverMovieWatched: nil, episodes: [(id: 9, watched: false)])
    XCTAssertTrue(view.episodeWatched(episodeId: 9, serverWatched: false))

    // Fresh server data now confirms watched — drop the override so the server drives.
    await view.reconcileWatched(movieItemId: 42, serverMovieWatched: nil, episodes: [(id: 9, watched: true)])
    XCTAssertFalse(view.episodeWatched(episodeId: 9, serverWatched: false))
  }

  func testMovieWatchedReconcilesFromFreshServerValue() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    try? await view.setMovieWatched(itemId: 42, value: true)
    await waitUntil("override") { view.movieWatched(itemId: 42, serverWatched: false) }

    await view.reconcileWatched(movieItemId: 42, serverMovieWatched: true, episodes: [])
    XCTAssertFalse(view.movieWatched(itemId: 42, serverWatched: false))
  }

  // MARK: - Vote

  func testVoteSendsOnceAndRemembersChoice() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    let result = try? await view.vote(itemId: 42, up: true)
    XCTAssertEqual(result?.voted, true)
    await waitUntil("vote remembered") { view.userVote(itemId: 42) == true }
    let calls = await service.calls()
    XCTAssertEqual(calls, [.vote(itemId: 42)])
  }

  func testVoteFailureClearsRememberedChoice() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    await service.setBehavior(.fail(TestError.boom))
    do {
      _ = try await view.vote(itemId: 42, up: true)
      XCTFail("Expected failure")
    } catch TestError.boom {
      // expected
    } catch {
      XCTFail("Unexpected error: \(error)")
    }
    await waitUntil("vote cleared") { view.userVote(itemId: 42) == nil }
  }

  // MARK: - Concurrency stress (same item, many parallel intents)

  func testStressManyParallelTogglesEndConsistent() async {
    let service = ScriptedUserActionsService()
    let (_, view) = makeState(actionsService: service)
    await view.seedIfAbsent(itemId: 42, folderIds: [], inWatchlist: false)
    await waitUntil("seed") { view.isBookmarked(itemId: 42, folderId: 7) == false }

    let rounds = 20
    await service.setBehavior(.block)
    var tasks: [Task<Void, Never>] = []
    for _ in 0..<rounds {
      tasks.append(Task { try? await view.setBookmark(itemId: 42, folderId: 7, isOn: true) })
      tasks.append(Task { try? await view.setBookmark(itemId: 42, folderId: 7, isOn: false) })
    }
    await service.waitForSubmissionCount(1)
    await service.releaseBlocked()
    for task in tasks { await task.value }

    // Concurrent task scheduling does not define which intent is last; regardless of that order,
    // the serialized journal and the simulated server must converge on the same state.
    let serverState = await service.serverBookmarkState(itemId: 42, folderId: 7) ?? false
    await waitUntil("settled") {
      view.isBookmarked(itemId: 42, folderId: 7) == serverState
    }
  }
}

// MARK: - Test doubles

private struct LegacyV3RecordFixture: Codable {
  let bookmarkFolderIds: [Int]
  let inWatchlist: Bool?
}

private struct LegacyV3LibraryFixture: Codable {
  let schemaVersion: Int
  let records: [ContentID: LegacyV3RecordFixture]
  let movieWatched: [ContentID: Bool]
  let episodeWatched: [EpisodeID: Bool]
  let audioPreferences: [ContentID: LibraryRepository.AudioPreference]
  let subtitlePreferences: [ContentID: LibraryRepository.SubtitlePreference]
  let userVotes: [ContentID: Bool]
}

private enum TestError: Error {
  case boom
}

/// Deterministic stand-in for `UserActionsService`: records calls, maintains a server-side model,
/// and can block / fail / cancel on demand.
private actor ScriptedUserActionsService: UserActionsService {
  enum Call: Equatable {
    case bookmark(itemId: Int, folderId: Int)
    case watchlist(itemId: Int)
    case watched(itemId: Int, video: Int?, season: Int?)
    case vote(itemId: Int)
  }

  enum Behavior {
    case succeed
    case fail(Error)
    case cancel
    /// The simulated server commits, but cancellation reaches the client instead of the response.
    case commitThenCancel
    case block
    /// First call blocks until released, then fails; subsequent calls succeed.
    case blockThenFailOnce
  }

  private var behavior: Behavior = .succeed
  private var recordedCalls: [Call] = []
  /// Every entry into a mutation method, before any gating — lets tests wait for commands to be
  /// *submitted* even while the service is blocked.
  private(set) var submissions = 0
  private var serverBookmarks: [String: Bool] = [:]
  private var serverWatchlists: [Int: Bool] = [:]
  private var blockedCallers: [CheckedContinuation<Void, Never>] = []

  func setBehavior(_ behavior: Behavior) { self.behavior = behavior }

  func calls() -> [Call] { recordedCalls }

  func serverBookmarkState(itemId: Int, folderId: Int) -> Bool? {
    serverBookmarks["\(itemId):\(folderId)"]
  }

  func waitForCallCount(_ count: Int) async {
    while recordedCalls.count < count {
      await Task.yield()
    }
  }

  func waitForSubmissionCount(_ count: Int) async {
    while submissions < count {
      await Task.yield()
    }
  }

  func releaseBlocked() {
    let callers = blockedCallers
    blockedCallers = []
    if case .block = behavior { behavior = .succeed }
    for caller in callers { caller.resume() }
  }

  private func gate() async throws {
    switch behavior {
    case .succeed:
      return
    case .fail(let error):
      throw error
    case .cancel:
      throw CancellationError()
    case .commitThenCancel:
      return
    case .block:
      await withCheckedContinuation { blockedCallers.append($0) }
    case .blockThenFailOnce:
      if submissions == 1 {
        await withCheckedContinuation { blockedCallers.append($0) }
        throw TestError.boom
      }
    }
  }

  func setBookmark(itemId: Int, folderId: Int, isOn: Bool) async throws {
    submissions += 1
    recordedCalls.append(.bookmark(itemId: itemId, folderId: folderId))
    let cancelAfterCommit: Bool
    if case .commitThenCancel = behavior {
      cancelAfterCommit = true
    } else {
      cancelAfterCommit = false
    }
    try await gate()
    serverBookmarks["\(itemId):\(folderId)"] = isOn
    if cancelAfterCommit { throw CancellationError() }
  }

  func toggleWatchlist(id: Int) async throws {
    submissions += 1
    recordedCalls.append(.watchlist(itemId: id))
    try await gate()
    serverWatchlists[id] = !(serverWatchlists[id] ?? false)
  }

  func toggleWatching(id: Int, video: Int?, season: Int?) async throws {
    submissions += 1
    recordedCalls.append(.watched(itemId: id, video: video, season: season))
    try await gate()
  }

  func vote(id: Int, like: Int) async throws -> VoteData {
    submissions += 1
    recordedCalls.append(.vote(itemId: id))
    try await gate()
    return VoteData(voted: true, total: nil, positive: nil, negative: nil, rating: nil)
  }

  func markWatch(id: Int, time: Int, video: Int?, season: Int?) async throws {}
  func fetchBookmarks() async throws -> [Bookmark] { [] }
  func createBookmarkFolder(title: String) async throws -> Int { 1 }
  func removeBookmarkFolder(id: Int) async throws {}
  func foldersContaining(itemId: Int) async throws -> [Int] { [] }
  func fetchWatchMark(id: Int, video: Int?, season: Int?) async throws -> WatchData {
    throw TestError.boom
  }
  func clearHistory(forItem id: Int) async throws {}
  func clearHistory(forMedia id: Int) async throws {}
}

// MARK: - Provider session isolation

@MainActor
final class ProviderSessionStoreTests: XCTestCase {
  private final class FakeAuth: ProviderAuthentication, @unchecked Sendable {
    let providerID: ProviderID
    var authorized = false
    init(providerID: ProviderID) { self.providerID = providerID }

    func currentSession() async -> ProviderSessionState {
      authorized
        ? ProviderSessionState(providerID: providerID, status: .authorized, capabilities: [.catalog])
        : .unauthorized(providerID)
    }

    func authorize() async throws -> ProviderSessionState {
      authorized = true
      return await currentSession()
    }

    func refresh() async throws -> ProviderSessionState { await currentSession() }

    func logout() async {
      authorized = false
    }
  }

  func testTwoProvidersCanStayLoggedInSimultaneously() async throws {
    let kino = FakeAuth(providerID: .kinoPub)
    let anime = FakeAuth(providerID: .anime365)
    let store = ProviderSessionStore(authenticators: [.kinoPub: kino, .anime365: anime])

    try await store.connect(.kinoPub)
    try await store.connect(.anime365)

    XCTAssertEqual(store.session(for: .kinoPub).status, .authorized)
    XCTAssertEqual(store.session(for: .anime365).status, .authorized)
    XCTAssertEqual(Set(store.authorizedProviders), Set([.kinoPub, .anime365]))
  }

  func testDisconnectingOneProviderLeavesTheOther() async throws {
    let kino = FakeAuth(providerID: .kinoPub)
    let anime = FakeAuth(providerID: .anime365)
    let store = ProviderSessionStore(authenticators: [.kinoPub: kino, .anime365: anime])
    try await store.connect(.kinoPub)
    try await store.connect(.anime365)

    await store.disconnect(.anime365)

    XCTAssertEqual(store.session(for: .anime365).status, .unauthorized)
    XCTAssertEqual(store.session(for: .kinoPub).status, .authorized)
  }

  func testLoadReflectsStoredSessions() async {
    let kino = FakeAuth(providerID: .kinoPub)
    kino.authorized = true
    let store = ProviderSessionStore(authenticators: [.kinoPub: kino])

    await store.load()

    XCTAssertEqual(store.session(for: .kinoPub).status, .authorized)
  }
}
