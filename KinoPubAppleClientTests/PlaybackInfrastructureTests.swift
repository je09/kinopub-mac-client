import AVFoundation
import CoreImage
import KinoPubBackend
import KinoPubDomain
import KinoPubKit
import XCTest
@testable import KinoPub

@MainActor
final class PlaybackSessionTests: XCTestCase {
  func testStateTransitionsDoNotRequireAVPlayer() async {
    let session = PlaybackSession()
    var state = await session.snapshot()
    XCTAssertEqual(state, .preparing)

    await session.becameReady()
    state = await session.snapshot()
    XCTAssertEqual(state, .ready)
    await session.rateChanged(1)
    state = await session.snapshot()
    XCTAssertEqual(state, .playing)
    await session.buffering()
    state = await session.snapshot()
    XCTAssertEqual(state, .buffering)
    await session.rateChanged(0)
    state = await session.snapshot()
    XCTAssertEqual(state, .paused)
    await session.finish()
    state = await session.snapshot()
    XCTAssertEqual(state, .finished)
  }

  func testRecoveryLadderIsFiniteAndOrdered() async {
    let session = PlaybackSession()
    let first = await session.beginRecovery()
    let second = await session.beginRecovery()
    let third = await session.beginRecovery()
    let exhausted = await session.beginRecovery()
    XCTAssertEqual(first, .hls4)
    XCTAssertEqual(second, .hls2)
    XCTAssertEqual(third, .http)
    XCTAssertNil(exhausted)
  }

  /// A stream that reaches `ready` proves the URL works, so a later expiry gets a full ladder
  /// again instead of inheriting the exhausted counter from the first recovery.
  func testReadyPlaybackRefillsTheRecoveryBudget() async {
    let session = PlaybackSession()
    _ = await session.beginRecovery()
    _ = await session.beginRecovery()
    _ = await session.beginRecovery()
    let exhausted = await session.beginRecovery()
    XCTAssertNil(exhausted)

    await session.becameReady()

    let refilled = await session.beginRecovery()
    XCTAssertEqual(refilled, .hls4)
  }

  func testEpisodeTransitionsRespectQueueBounds() {
    let episodes = [QueueItem(id: 10), QueueItem(id: 20), QueueItem(id: 30)]
    let navigator = PlaybackQueueNavigator(items: episodes)

    XCTAssertEqual(navigator.adjacent(to: 20, offset: -1), episodes[0])
    XCTAssertEqual(navigator.adjacent(to: 20, offset: 1), episodes[2])
    XCTAssertNil(navigator.adjacent(to: 10, offset: -1))
    XCTAssertNil(navigator.adjacent(to: 30, offset: 1))
    XCTAssertEqual(navigator.availability(for: 20).previous, true)
    XCTAssertEqual(navigator.availability(for: 20).next, true)
  }

  func testResumeIsLocalFirstWithServerFallback() {
    // The device's own history is the source of truth; the server fills in only when local is empty.
    XCTAssertEqual(PlaybackResumePosition.best(remote: 40, local: 75), 75)
    XCTAssertEqual(PlaybackResumePosition.best(remote: 90, local: 30), 30)
    XCTAssertEqual(PlaybackResumePosition.best(remote: 90, local: 0), 90)
    XCTAssertNil(PlaybackResumePosition.best(remote: 0, local: 0))
  }
}

private struct QueueItem: Identifiable, Equatable {
  let id: Int
}

@MainActor
final class WatchProgressSyncTests: XCTestCase {
  func testFinalWatchMarkIsDelivered() async {
    let service = ControlledUserActionsService()
    let sync = WatchProgressSync(
      actionsService: service, supportedProvider: ProviderID(rawValue: "kino.pub")!)
    let finalMark = WatchProgressMark(
      id: 42, provider: ProviderID(rawValue: "kino.pub")!, video: 3, season: 2, time: 3_600)

    await sync.enqueue(finalMark)
    await service.waitForCallCount(1)
    await service.releaseFirstCall()
    await sync.waitUntilIdle()

    let calls = await service.recordedCalls()
    XCTAssertEqual(calls.map(\.time), [3_600])
  }
}

nonisolated private final class StubPlaybackRepository: PlaybackRepository {
  let source: PlaybackSource
  let subtitleData: Data?
  init(source: PlaybackSource, subtitleData: Data?) {
    self.source = source
    self.subtitleData = subtitleData
  }
  func playbackSource(
    for contentID: ContentID,
    episode: EpisodeID?,
    translation: TranslationID?
  ) async throws -> PlaybackSource { source }
  func subtitleData(for url: URL) async throws -> Data? { subtitleData }
}

final class PlaybackSourceRepositoryTests: XCTestCase {
  func testSignedURLFallbackUsesRequestedRecoverySource() async throws {
    let file = makeFile()
    let remote = PlaybackSourceRemoteStub(files: [file])
    let repository = PlaybackSourceRepository(
      downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: []),
      remote: remote,
      fileMetadata: InMemoryFileMetadataReader())
    let descriptor = PlaybackSourceDescriptor(
      contentID: ContentID(provider: .kinoPub, integerValue: 1),
      mediaID: 42,
      episodeID: nil,
      files: [file],
      trailerURL: nil,
      isThreeDimensional: false)

    let source = try await repository.refreshedSource(
      for: descriptor,
      source: .hls2,
      maximumResolution: 1080)

    XCTAssertEqual(
      source,
      .remote(RemotePlaybackSource(
        url: URL(string: "https://cdn.test/hls2")!,
        recovery: .hls2,
        subtitleURL: nil,
        audioLanguage: nil)))
    let requests = await remote.requests
    XCTAssertEqual(requests, [.init(mediaID: 42, file: "/video/42.mp4", type: "hls2")])
  }

  func testDisappearedLocalFileIsRejected() async {
    let repository = PlaybackSourceRepository(
      downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: []),
      remote: PlaybackSourceRemoteStub(files: []),
      fileMetadata: InMemoryFileMetadataReader())

    let exists = await repository.sourceStillExists(.local(URL(fileURLWithPath: "/missing/movie.mp4")))

    XCTAssertFalse(exists)
  }

  func testRefreshedFilesAreKeyedByContentID() async throws {
    let file = makeFile()
    let remote = PlaybackSourceRemoteStub(files: [file])
    let repository = PlaybackSourceRepository(
      downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: []),
      remote: remote,
      fileMetadata: InMemoryFileMetadataReader())
    let kinoPub = PlaybackSourceDescriptor(
      contentID: ContentID(provider: .kinoPub, integerValue: 1),
      mediaID: 42,
      episodeID: nil,
      files: [file],
      trailerURL: nil,
      isThreeDimensional: false)
    let anime365 = PlaybackSourceDescriptor(
      contentID: ContentID(provider: .anime365, integerValue: 1),
      mediaID: 42,
      episodeID: nil,
      files: [file],
      trailerURL: nil,
      isThreeDimensional: false)

    // First request populates the cache for kino.pub:1.
    _ = try await repository.refreshedSource(for: kinoPub, source: .hls2, maximumResolution: nil)
    // A different provider with the same numeric media id must NOT hit the same cache entry.
    _ = try await repository.refreshedSource(for: anime365, source: .hls2, maximumResolution: nil)

    let requests = await remote.requests
    XCTAssertEqual(requests.map(\.mediaID), [42, 42])
  }

  /// kino.pub's embedded hls4 URL is already signed and short-lived: playing from stale item
  /// metadata is the 403 the recovery ladder then has to clean up. The initial source mints its own.
  func testInitialHLSSourceIsMintedInsteadOfReusingItemMetadata() async throws {
    let file = makeFile()
    let remote = PlaybackSourceRemoteStub(files: [file])
    let repository = PlaybackSourceRepository(
      downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: []),
      remote: remote,
      fileMetadata: InMemoryFileMetadataReader())

    let source = try await repository.resolveInitialSource(for: makeDescriptor(files: [file]), mode: .media)

    XCTAssertEqual(source.url, URL(string: "https://cdn.test/hls4"))
    let requests = await remote.requests
    XCTAssertEqual(requests, [.init(mediaID: 0, file: "/video/42.mp4", type: "hls4")])
  }

  func testInitialHLSSourceFallsBackToItemMetadataWhenMintingFails() async throws {
    let file = makeFile()
    let remote = PlaybackSourceRemoteStub(files: [file], mintFails: true)
    let repository = PlaybackSourceRepository(
      downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: []),
      remote: remote,
      fileMetadata: InMemoryFileMetadataReader())

    let source = try await repository.resolveInitialSource(for: makeDescriptor(files: [file]), mode: .media)

    XCTAssertEqual(source.url, URL(string: "https://cdn.test/hls4.m3u8"))
  }

  /// 3D always plays the progressive rendition, which carries the same expiring signature.
  func testProgressiveSourceIsMintedForTheSelectedRendition() async throws {
    let file = makeFile()
    let remote = PlaybackSourceRemoteStub(files: [file])
    let repository = PlaybackSourceRepository(
      downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: []),
      remote: remote,
      fileMetadata: InMemoryFileMetadataReader())

    let source = try await repository.resolveInitialSource(
      for: makeDescriptor(files: [file], isThreeDimensional: true),
      mode: .media)

    XCTAssertEqual(source.url, URL(string: "https://cdn.test/http"))
    let requests = await remote.requests
    XCTAssertEqual(requests, [.init(mediaID: 0, file: "/video/42.mp4", type: "http")])
  }

  func testExternalSubtitlesComeFromTheItemsMediaLinks() async {
    let track = makeSubtitleTrack()
    let remote = PlaybackSourceRemoteStub(files: [makeFile()], subtitles: [track])
    let repository = PlaybackSourceRepository(
      downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: []),
      remote: remote,
      fileMetadata: InMemoryFileMetadataReader())

    let tracks = await repository.externalSubtitles(for: makeDescriptor(files: [makeFile()]))

    XCTAssertEqual(tracks, [track])
  }

  /// Items whose playback the provider resolves itself (Anime365) carry their subtitle in the
  /// resolved source; there is no media-links call to make for them.
  func testExternalSubtitlesAreEmptyWithoutInlineFiles() async {
    let remote = PlaybackSourceRemoteStub(files: [], subtitles: [makeSubtitleTrack()])
    let repository = PlaybackSourceRepository(
      downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: []),
      remote: remote,
      fileMetadata: InMemoryFileMetadataReader())

    let tracks = await repository.externalSubtitles(for: makeDescriptor(files: []))

    XCTAssertTrue(tracks.isEmpty)
  }

  /// The listed subtitle link is signed and short-lived, so picking a track re-resolves it by id
  /// rather than downloading whatever URL the menu was built from.
  func testSubtitleDownloadUsesAFreshlyResolvedURL() async {
    let listed = makeSubtitleTrack(url: "https://cdn.test/stale/rus.srt")
    let fresh = makeSubtitleTrack(url: "https://cdn.test/fresh/rus.srt")
    let remote = PlaybackSourceRemoteStub(
      files: [makeFile()],
      subtitles: [fresh],
      subtitleBytes: Data("1\n00:00:01,000 --> 00:00:02,000\nПривет\n".utf8))
    let repository = PlaybackSourceRepository(
      downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: []),
      remote: remote,
      fileMetadata: InMemoryFileMetadataReader())

    let data = await repository.externalSubtitleData(
      for: listed,
      in: makeDescriptor(files: [makeFile()]))

    XCTAssertNotNil(data)
    let downloads = await remote.subtitleDownloads
    XCTAssertEqual(downloads, [URL(string: "https://cdn.test/fresh/rus.srt")!])
  }

  private func makeSubtitleTrack(url: String = "https://cdn.test/rus.srt") -> PlaybackSubtitleTrack {
    PlaybackSubtitleTrack(
      id: "/a/71/29725.srt",
      language: "rus",
      url: URL(string: url)!,
      isForced: false,
      shift: 0)
  }

  private func makeDescriptor(
    files: [PlaybackFile],
    isThreeDimensional: Bool = false
  ) -> PlaybackSourceDescriptor {
    PlaybackSourceDescriptor(
      contentID: ContentID(provider: .kinoPub, integerValue: 1),
      mediaID: 42,
      episodeID: nil,
      files: files,
      trailerURL: nil,
      isThreeDimensional: isThreeDimensional)
  }

  private func makeFile() -> PlaybackFile {
    PlaybackFile(
      quality: "1080p",
      qualityID: 1,
      width: 1920,
      height: 1080,
      filePath: "/video/42.mp4",
      httpURL: "https://cdn.test/video.mp4",
      hls4URL: "https://cdn.test/hls4.m3u8")
  }
}

private actor PlaybackSourceRemoteStub: PlaybackSourceRemote {
  struct Request: Equatable {
    let mediaID: Int
    let file: String
    let type: String
  }

  struct MintFailure: Error {}

  let loadedFiles: [PlaybackFile]
  let mintFails: Bool
  let loadedSubtitles: [PlaybackSubtitleTrack]
  let subtitleBytes: Data?
  private(set) var requests: [Request] = []
  private(set) var subtitleDownloads: [URL] = []
  private var currentMediaID = 0

  init(
    files: [PlaybackFile],
    mintFails: Bool = false,
    subtitles: [PlaybackSubtitleTrack] = [],
    subtitleBytes: Data? = nil
  ) {
    self.loadedFiles = files
    self.mintFails = mintFails
    self.loadedSubtitles = subtitles
    self.subtitleBytes = subtitleBytes
  }

  func files(mediaID: Int) async throws -> [PlaybackFile] {
    currentMediaID = mediaID
    return loadedFiles
  }

  func subtitles(mediaID: Int) async throws -> [PlaybackSubtitleTrack] {
    currentMediaID = mediaID
    return loadedSubtitles
  }

  func subtitleData(at url: URL) async throws -> Data {
    subtitleDownloads.append(url)
    guard let subtitleBytes else { throw MintFailure() }
    return subtitleBytes
  }

  func signedURL(file: String, type: String) async throws -> URL {
    requests.append(.init(mediaID: currentMediaID, file: file, type: type))
    if mintFails { throw MintFailure() }
    return URL(string: "https://cdn.test/\(type)")!
  }

  nonisolated func canRecover(after kind: PlaybackFailureKind) -> Bool {
    kind == .forbidden
  }
}

@MainActor
final class AVPlayerControllerTests: XCTestCase {
  func testTeardownRemovesEndObserverAndIsIdempotent() async {
    let center = NotificationCenter()
    let controller = AVPlayerController(notificationCenter: center)
    let item = controller.replaceCurrentItem(
      url: URL(fileURLWithPath: "/nonexistent/test.mp4"),
      maximumResolution: nil)
    var finishCount = 0
    controller.onItemFinished = { finishCount += 1 }

    center.post(name: .AVPlayerItemDidPlayToEndTime, object: item)
    await Task.yield()
    XCTAssertEqual(finishCount, 1)

    controller.teardown()
    controller.teardown()
    center.post(name: .AVPlayerItemDidPlayToEndTime, object: item)

    XCTAssertTrue(controller.isTornDown)
    XCTAssertEqual(finishCount, 1)
  }
}

@MainActor
final class ThreeDVideoCompositionTests: XCTestCase {
  func testEyeExtractionRestoresFullFrameExtent() {
    let image = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 1920, height: 1080))

    for mode in [ThreeDMode.sbsMono, .ouMono] {
      let eyes = ThreeDVideoComposition.eyeImages(source: image, mode: mode)
      XCTAssertEqual(eyes.left.extent, image.extent)
      XCTAssertEqual(eyes.right.extent, image.extent)
    }
  }
}

final class VideoContentPlaybackSourceRemoteFailureMessageTests: XCTestCase {
  func test403IsWordedAsRateLimitForKinoPub() {
    let remote = VideoContentPlaybackSourceRemote(contentService: VideoContentServiceMock())
    // kino.pub signals rate limiting with 403; an AVPlayer 403 also arrives as
    // NSURLErrorNoPermissionsToReadFile.
    XCTAssertEqual(
      remote.failureMessage(nsError: nil, statusCode: 403),
      "KinoPub has received too many requests. Wait a minute, then try again.")
    XCTAssertEqual(
      remote.failureMessage(
        nsError: NSError(domain: NSURLErrorDomain, code: NSURLErrorNoPermissionsToReadFile),
        statusCode: nil),
      "KinoPub has received too many requests. Wait a minute, then try again.")
    // Other codes keep the shared mapping.
    XCTAssertEqual(
      remote.failureMessage(nsError: nil, statusCode: 503),
      "The video server is having problems. Try again later.")
  }
}

nonisolated func XCTUnwrapAsync<T>(_ value: T?) async throws -> T {
  try XCTUnwrap(value)
}

final class SubtitleCueParserTests: XCTestCase {
  func testParsesVttCuesWithOptionalHours() {
    let vtt = Data("""
    WEBVTT

    00:14.550 --> 00:16.609
    Пауэртрон!

    01:02:03.000 --> 01:02:05.500
    Специальная атака!
    """.utf8)
    let cues = SubtitleCueParser.parse(vtt)
    XCTAssertEqual(cues.count, 2)
    XCTAssertEqual(cues[0].start, 14.55, accuracy: 0.001)
    XCTAssertEqual(cues[0].end, 16.609, accuracy: 0.001)
    XCTAssertEqual(cues[0].text, "Пауэртрон!")
    XCTAssertEqual(cues[1].start, 3723, accuracy: 0.001)
    XCTAssertEqual(cues[1].text, "Специальная атака!")
  }

  func testRejectsHtmlLoginPage() {
    let html = Data("<!DOCTYPE html>...".utf8)
    XCTAssertTrue(SubtitleCueParser.parse(html).isEmpty)
  }

  func testStripsWebVTTInlineTagsFromCueText() {
    let vtt = Data("""
    WEBVTT

    00:01.000 --> 00:02.000
    <b>Привет</b> <i>мир</i> <c.red>!</c>
    """.utf8)
    let cues = SubtitleCueParser.parse(vtt)
    XCTAssertEqual(cues.first?.text, "Привет мир !")
  }

  func testIgnoresHeaderAndStyleLines() {
    let vtt = Data("""
    WEBVTT

    STYLE
    ::cue { color: red }

    NOTE comment

    00:01.000 --> 00:02.000
    Hi
    """.utf8)
    let cues = SubtitleCueParser.parse(vtt)
    XCTAssertEqual(cues.count, 1)
    XCTAssertEqual(cues[0].text, "Hi")
  }

  /// kino.pub ships SubRip, not WebVTT: numbered blocks and a comma before the milliseconds.
  func testParsesSubRipBlocks() {
    let srt = Data("""
    1
    00:00:14,550 --> 00:00:16,609
    Пауэртрон!

    2
    01:02:03,000 --> 01:02:05,500
    Специальная
    атака!
    """.utf8)
    let cues = SubtitleCueParser.parse(srt)
    XCTAssertEqual(cues.count, 2)
    XCTAssertEqual(cues[0].start, 14.55, accuracy: 0.001)
    XCTAssertEqual(cues[0].text, "Пауэртрон!")
    XCTAssertEqual(cues[1].start, 3723, accuracy: 0.001)
    XCTAssertEqual(cues[1].text, "Специальная\nатака!")
  }

  func testAppliesProviderDeclaredShiftAndClampsAtZero() {
    let srt = Data("""
    1
    00:00:10,000 --> 00:00:12,000
    Late

    2
    00:00:01,000 --> 00:00:02,000
    Early
    """.utf8)
    let cues = SubtitleCueParser.parse(srt, shift: -3)
    XCTAssertEqual(cues[0].start, 7, accuracy: 0.001)
    XCTAssertEqual(cues[0].end, 9, accuracy: 0.001)
    XCTAssertEqual(cues[1].start, 0, accuracy: 0.001)
  }

  /// Russian .srt files are commonly windows-1251, which is not valid UTF-8 at all.
  func testDecodesWindows1251SubRip() throws {
    let text = """
    1
    00:00:01,000 --> 00:00:02,000
    Привет
    """
    let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
      CFStringEncoding(CFStringEncodings.windowsCyrillic.rawValue)))
    let data = try XCTUnwrap(text.data(using: encoding))

    let cues = SubtitleCueParser.parse(data)

    XCTAssertEqual(cues.first?.text, "Привет")
  }

  func testStripsSubRipPositioningTags() {
    let srt = Data("""
    1
    00:00:01,000 --> 00:00:02,000
    {\\an8}Наверху
    """.utf8)
    XCTAssertEqual(SubtitleCueParser.parse(srt).first?.text, "Наверху")
  }
}

final class SubtitleMaterializationTests: XCTestCase {
  func testSessionProtectedSubtitlesAreMaterializedLocally() async throws {
    let vtt = Data("WEBVTT\n\n00:01.000 --> 00:02.000\nHello\n".utf8)
    let repository = PlaybackSourceRepository(
      downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>(inMemoryFiles: []),
      remote: PlaybackSourceRemoteStub(files: []),
      fileMetadata: InMemoryFileMetadataReader(),
      playbackRepository: StubPlaybackRepository(
        source: PlaybackSource(
          url: URL(string: "https://cdn.test/stream.mp4")!,
          isRemote: true,
          subtitleURL: URL(string: "https://smotret-anime.com/translations/vtt/42")!),
        subtitleData: vtt),
      subtitleMaterializer: SystemSubtitleFileMaterializer())
    let descriptor = PlaybackSourceDescriptor(
      contentID: ContentID(provider: .anime365, integerValue: 42),
      mediaID: 42,
      episodeID: nil,
      files: [],
      trailerURL: nil,
      isThreeDimensional: false)

    let localURL = try await XCTUnwrapAsync(
      await repository.materializeSubtitle(
        for: URL(string: "https://smotret-anime.com/translations/vtt/42")!))
    XCTAssertEqual(try Data(contentsOf: localURL), vtt)
    XCTAssertEqual(localURL.pathExtension, "vtt")
    XCTAssertTrue(localURL.isFileURL)
  }

}
