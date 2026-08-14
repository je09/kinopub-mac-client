import XCTest
import KinoPubBackend
import KinoPubDomain
@testable import KinoPubData

final class PlaybackRepositoryAdapterTests: XCTestCase {
  private func makeFile(hls4: String = "", http: String = "") -> FileInfo {
    FileInfo(
      codec: "h264",
      w: 1920,
      h: 1080,
      quality: "1080p",
      qualityID: 1,
      file: nil,
      url: URLInfo(http: http, hls: "", hls4: hls4, hls2: ""))
  }

  func testResolvesHLS4Source() async throws {
    let links = MediaLinksData(
      id: 42,
      files: [makeFile(), makeFile(hls4: "https://cdn.example/master.m3u8")],
      subtitles: nil,
      thumbnail: nil)
    let client = HTTPClientStub(response: links)

    let source = try await PlaybackRepositoryAdapter(client: client).playbackSource(
      for: ContentID(provider: .kinoPub, integerValue: 42)!,
      episode: nil,
      translation: nil)

    XCTAssertEqual(source.url.absoluteString, "https://cdn.example/master.m3u8")
    XCTAssertTrue(source.isRemote)
    XCTAssertTrue(client.lastRequest is MediaLinksRequest)
    XCTAssertEqual(client.lastRequest?.parameters?["mid"]?.encodedValue, "42")
  }

  func testEpisodeIDAddressesMediaLinks() async throws {
    let links = MediaLinksData(
      id: 11,
      files: [makeFile(http: "https://cdn.example/prog.mp4")],
      subtitles: nil,
      thumbnail: nil)
    let client = HTTPClientStub(response: links)

    let source = try await PlaybackRepositoryAdapter(client: client).playbackSource(
      for: ContentID(provider: .kinoPub, integerValue: 9)!,
      episode: EpisodeID(provider: .kinoPub, integerValue: 11)!,
      translation: nil)

    XCTAssertEqual(source.url.absoluteString, "https://cdn.example/prog.mp4")
    XCTAssertEqual(client.lastRequest?.parameters?["mid"]?.encodedValue, "11")
  }

  func testEmptyFilesAreUnavailable() async {
    let client = HTTPClientStub(response: MediaLinksData(id: 1, files: [], subtitles: nil, thumbnail: nil))

    do {
      _ = try await PlaybackRepositoryAdapter(client: client).playbackSource(
        for: ContentID(provider: .kinoPub, integerValue: 1)!,
        episode: nil,
        translation: nil)
      XCTFail("Expected unavailable error")
    } catch let error as MediaError {
      guard case .unavailable = error else {
        XCTFail("Expected unavailable, got \(error)")
        return
      }
    } catch {
      XCTFail("Expected MediaError, got \(error)")
    }
  }

  func testForeignTranslationIsRejected() async {
    let client = HTTPClientStub(response: MediaLinksData(id: 1, files: [], subtitles: nil, thumbnail: nil))

    do {
      _ = try await PlaybackRepositoryAdapter(client: client).playbackSource(
        for: ContentID(provider: .kinoPub, integerValue: 1)!,
        episode: nil,
        translation: TranslationID(provider: .anime365, integerValue: 1)!)
      XCTFail("Expected invalid content error")
    } catch let error as MediaError {
      guard case .invalidContent = error else {
        XCTFail("Expected invalidContent, got \(error)")
        return
      }
    } catch {
      XCTFail("Expected MediaError, got \(error)")
    }
  }
}

private final class HTTPClientStub<T: Decodable>: HTTPClient, @unchecked Sendable {
  private let response: T
  private(set) var lastRequest: (any Endpoint)?

  init(response: T) {
    self.response = response
  }

  func performRequest<U: Decodable>(
    with requestData: Endpoint,
    decodingType: U.Type,
    forceRefresh: Bool
  ) async throws -> U {
    lastRequest = requestData
    guard let response = response as? U else {
      throw APIClientError.invalidRequest("stub response type mismatch")
    }
    return response
  }

  func clearCache() {}
}
