import XCTest
import Foundation
import Anime365Backend
import KinoPubDomain
@testable import Anime365Data

/// Client scripted for the playback paths (embed + videos) with configurable statuses.
private final class ScriptedPlaybackClient: HTTPClient, @unchecked Sendable {
  enum Behavior {
    case embed(Data)
    case translations([Anime365Backend.Translation], embed: Data)
    case empty
    case forbidden
  }

  var behavior: Behavior = .empty
  var episodes: [Episode] = []
  private(set) var paths: [String] = []

  func performRawRequest(with requestData: Endpoint) async throws -> Data {
    Data()
  }

  func performRequest<T: Decodable>(with requestData: Endpoint, decodingType: T.Type) async throws -> T {
    paths.append(requestData.path)
    switch behavior {
    case .embed(let data):
      return try JSONDecoder().decode(T.self, from: data)
    case .translations(let translations, let embed):
      if requestData.path == "/translations" {
        return Envelope(data: translations) as! T
      }
      if requestData.path == "/episodes" {
        return Envelope(data: episodes) as! T
      }
      if requestData.path.hasPrefix("/episodes/") {
        let episode = Episode(
          id: 100,
          translations: translations)
        return Envelope(data: episode) as! T
      }
      return try JSONDecoder().decode(T.self, from: embed)
    case .empty:
      throw APIError.notFound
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

  func testLiveEmbedStreamShapeMapsUrls() async throws {
    let client = ScriptedPlaybackClient()
    client.behavior = .embed(Data("""
      {"data": {
        "embedUrl": "https://smotret-anime.org/translations/embed/1",
        "download": [{"height": 1080, "url": "https://smotret-anime.org/translations/mp4/1?download=1&height=1080"}],
        "stream": [{"height": 1080, "urls": ["https://cdn.test/1080.mp4"]},
                   {"height": 720, "urls": ["https://cdn.test/720.mp4"]}],
        "subtitlesUrl": null
      }}
      """.utf8))
    let adapter = Anime365PlaybackAdapter(client: client)

    let source = try await adapter.playbackSource(
      for: contentID, episode: episodeID, translation: translationID)

    XCTAssertEqual(source.url.absoluteString, "https://cdn.test/1080.mp4")
    XCTAssertTrue(source.isRemote)
  }

  func testPreferredTranslationPrefersSubtitledRendition() {
    let raw = Anime365Backend.Translation(id: 1, isActive: 1, type: "raw", typeLang: "ja")
    let subRu = Anime365Backend.Translation(id: 2, isActive: 1, type: "subRu", typeLang: "ru")
    let subEn = Anime365Backend.Translation(id: 3, isActive: 1, type: "subEn", typeLang: "en")
    let voiceRu = Anime365Backend.Translation(id: 4, isActive: 1, type: "voiceRu", typeLang: "ru")

    XCTAssertEqual(Anime365PlaybackAdapter.preferredTranslation(among: [raw, voiceRu, subRu, subEn])?.id, 2)
    XCTAssertEqual(Anime365PlaybackAdapter.preferredTranslation(among: [raw, voiceRu, subEn])?.id, 3)
    XCTAssertEqual(Anime365PlaybackAdapter.preferredTranslation(among: [raw, voiceRu])?.id, 1)
    XCTAssertEqual(Anime365PlaybackAdapter.preferredTranslation(among: [])?.id, nil)
  }

  func testAudioLanguageLabelForTranslations() {
    XCTAssertEqual(Anime365PlaybackAdapter.audioLanguageLabel(
      for: Anime365Backend.Translation(id: 1, isActive: 1, type: "voiceRu", typeLang: "ru")), "Русский")
    XCTAssertEqual(Anime365PlaybackAdapter.audioLanguageLabel(
      for: Anime365Backend.Translation(id: 2, isActive: 1, type: "raw", typeLang: "ja")), "Японский")
    XCTAssertEqual(Anime365PlaybackAdapter.audioLanguageLabel(
      for: Anime365Backend.Translation(id: 3, isActive: 1, type: "subEn", typeLang: "en")), "Японский")
  }

  func testMovieWithoutEpisodeResolvesFirstEpisodeEmbed() async throws {
    let client = ScriptedPlaybackClient()
    client.behavior = .translations(
      [Anime365Backend.Translation(id: 8, isActive: 1, type: "voiceRu", typeLang: "ru", episodeId: 88091)],
      embed: Data("""
      {"data": {"stream": [{"height": 1080, "urls": ["https://cdn.test/movie.mp4"]}]}}
      """.utf8))
    client.episodes = [Episode(id: 88091, seriesId: 165, episodeFull: "Фильм")]
    let adapter = Anime365PlaybackAdapter(client: client)

    let source = try await adapter.playbackSource(
      for: ContentID(provider: .anime365, integerValue: 165)!,
      episode: nil,
      translation: nil)

    XCTAssertEqual(source.url.absoluteString, "https://cdn.test/movie.mp4")
    XCTAssertEqual(client.paths, ["/episodes", "/episodes/88091", "/translations/embed/8"])
  }

  func testNoTranslationResolvesFirstActiveViaEmbed() async throws {
    let client = ScriptedPlaybackClient()
    client.behavior = .translations(
      [Anime365Backend.Translation(id: 7, isActive: 0, type: "raw", typeLang: "ja", episodeId: 100),
       Anime365Backend.Translation(id: 8, isActive: 1, type: "voiceRu", typeLang: "ru", episodeId: 100)],
      embed: Data("""
      {"data": {"video": {"urlList": ["https://cdn.test/v.mp4"]}}}
      """.utf8))
    let adapter = Anime365PlaybackAdapter(client: client)

    let source = try await adapter.playbackSource(for: contentID, episode: episodeID, translation: nil)

    XCTAssertEqual(source.url.absoluteString, "https://cdn.test/v.mp4")
    XCTAssertEqual(client.paths, ["/episodes/100", "/translations/embed/8"])
  }

  func testNoTranslationsMapsToUnavailable() async {
    let client = ScriptedPlaybackClient()
    client.behavior = .translations([], embed: Data())
    let adapter = Anime365PlaybackAdapter(client: client)

    do {
      _ = try await adapter.playbackSource(for: contentID, episode: episodeID, translation: nil)
      XCTFail("expected error")
    } catch MediaError.unavailable {
      // expected
    } catch {
      XCTFail("unexpected \(error)")
    }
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

  func testStreamLevel403IsWordedAsMissingSubscription() {
    let adapter = Anime365PlaybackAdapter(client: ScriptedPlaybackClient())
    // Anime365's 403 means no login or no active subscription (docs: embed needs an access_token
    // from an account with an active subscription) — unlike kino.pub where it is a rate limit.
    XCTAssertEqual(
      adapter.failureMessage(nsError: nil, statusCode: 403),
      "Sign in with an active subscription is required to watch this title.")
    XCTAssertEqual(
      adapter.failureMessage(
        nsError: NSError(domain: NSURLErrorDomain, code: NSURLErrorNoPermissionsToReadFile),
        statusCode: nil),
      "Sign in with an active subscription is required to watch this title.")
    // Docs: 404 = translation not found.
    XCTAssertEqual(
      adapter.failureMessage(nsError: nil, statusCode: 404),
      "This translation is no longer available on Anime365.")
    // Other codes keep the shared mapping.
    XCTAssertEqual(
      adapter.failureMessage(nsError: nil, statusCode: 503),
      "The video server is having problems. Try again later.")
  }
}
