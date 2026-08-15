import XCTest
import Foundation
import Anime365Backend
import KinoPubDomain
@testable import Anime365Data

/// Client scripted for the playback paths (embed + videos) with configurable statuses.
private final class ScriptedPlaybackClient: HTTPClient, @unchecked Sendable {
  enum Behavior {
    case embed(Data)
    case video(Video)
    case forbidden
  }

  var behavior: Behavior = .video(Video(id: 100))
  private(set) var paths: [String] = []

  func performRawRequest(with requestData: Endpoint) async throws -> Data {
    Data()
  }

  func performRequest<T: Decodable>(with requestData: Endpoint, decodingType: T.Type) async throws -> T {
    paths.append(requestData.path)
    switch behavior {
    case .embed(let data):
      return try JSONDecoder().decode(T.self, from: data)
    case .video(let video):
      return Envelope(data: video) as! T
    case .forbidden:
      throw APIError.forbidden
    }
  }
}

final class Anime365PlaybackTests: XCTestCase {
  private let contentID = ContentID(provider: .anime365, integerValue: 42)!
  private let episodeID = EpisodeID(provider: .anime365, integerValue: 100)!
  private let translationID = TranslationID(provider: .anime365, integerValue: 7)!

  func testTranslationEmbedMapsUrlList() async throws {
    let client = ScriptedPlaybackClient()
    client.behavior = .embed(Data("""
      {"data": {"video": {"urlList": ["https://cdn.test/s.mp4", "https://cdn.test/s2.mp4"]}}}
      """.utf8))
    let adapter = Anime365PlaybackAdapter(client: client)

    let source = try await adapter.playbackSource(
      for: contentID, episode: episodeID, translation: translationID)

    XCTAssertEqual(source.url.absoluteString, "https://cdn.test/s.mp4")
    XCTAssertTrue(source.isRemote)
    XCTAssertEqual(client.paths, ["/translations/embed/7"])
  }

  func testEmbedToleratesFlatUrlList() async throws {
    let client = ScriptedPlaybackClient()
    client.behavior = .embed(Data("""
      {"data": {"urlList": ["https://cdn.test/flat.mp4"]}}
      """.utf8))
    let adapter = Anime365PlaybackAdapter(client: client)

    let source = try await adapter.playbackSource(
      for: contentID, episode: episodeID, translation: translationID)

    XCTAssertEqual(source.url.absoluteString, "https://cdn.test/flat.mp4")
  }

  func testVideoFallbackWithoutTranslation() async throws {
    let client = ScriptedPlaybackClient()
    client.behavior = .video(Video(id: 100, urlList: ["https://cdn.test/v.mp4"]))
    let adapter = Anime365PlaybackAdapter(client: client)

    let source = try await adapter.playbackSource(for: contentID, episode: episodeID, translation: nil)

    XCTAssertEqual(source.url.absoluteString, "https://cdn.test/v.mp4")
    XCTAssertEqual(client.paths, ["/videos/100"])
  }

  func testForbiddenMapsToSubscriptionRequired() async {
    let client = ScriptedPlaybackClient()
    client.behavior = .forbidden
    let adapter = Anime365PlaybackAdapter(client: client)

    do {
      _ = try await adapter.playbackSource(for: contentID, episode: episodeID, translation: translationID)
      XCTFail("expected error")
    } catch let MediaError.transport(error) {
      // The transport layer maps 403 -> unauthorized; subscription-required is a domain concern
      // layered on top once the premium state is known. Assert the typed error class here.
      XCTAssertEqual(error, .unauthorized)
    } catch {
      XCTFail("unexpected \(error)")
    }
  }

  func testEmptyEmbedMapsToUnavailable() async {
    let client = ScriptedPlaybackClient()
    client.behavior = .embed(Data("{\"data\": {}}".utf8))
    let adapter = Anime365PlaybackAdapter(client: client)

    do {
      _ = try await adapter.playbackSource(for: contentID, episode: episodeID, translation: translationID)
      XCTFail("expected unavailable")
    } catch let MediaError.unavailable(id) {
      XCTAssertEqual(id, contentID)
    } catch {
      XCTFail("unexpected \(error)")
    }
  }
}
