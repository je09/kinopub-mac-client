import XCTest
import Foundation
import Anime365Backend
import KinoPubDomain
@testable import Anime365Data

final class Anime365MapperTests: XCTestCase {
  private func seriesFixture() -> Series {
    Series(
      id: 42,
      myAnimeListId: 5114,
      myAnimeListScore: 8.5,
      worldArtScore: 8.2,
      numberOfEpisodes: 47,
      season: "winter",
      year: 2006,
      type: "anime",
      typeTitle: "Anime",
      isActive: 1,
      isAiring: 0,
      isHentai: 0,
      posterUrl: "https://example.test/poster.jpg",
      posterUrlSmall: "https://example.test/poster_small.jpg",
      titles: ["ru": "Нана", "original": "Nana"],
      links: [:])
  }

  func testMapsSeriesToSummaryWithAnimeKind() {
    let summary = Anime365Mapper.summary(from: seriesFixture())
    XCTAssertEqual(summary?.id, ContentID(provider: .anime365, integerValue: 42))
    XCTAssertEqual(summary?.title, "Нана")
    XCTAssertEqual(summary?.year, 2006)
    XCTAssertEqual(summary?.kind, .anime)
    XCTAssertEqual(summary?.posters.medium, "https://example.test/poster.jpg")
  }

  func testTitleWithoutKnownLanguagesFallsBackToTypeTitle() {
    let series = Series(id: 1, typeTitle: "Anime", titles: [:])
    XCTAssertEqual(Anime365Mapper.summary(from: series)?.title, "Anime")
  }

  func testMapsDetailsWithMalReferenceAndSeason() {
    let episode = Episode(id: 100, seriesId: 42, episodeFull: "S1E1", episodeInt: 1, episodeTitle: "Episode One")
    let details = Anime365Mapper.details(from: seriesFixture(), episodes: [episode])
    XCTAssertEqual(details?.contentID, ContentID(provider: .anime365, integerValue: 42))
    XCTAssertEqual(details?.kind, .anime)
    XCTAssertEqual(details?.metadata.externalIDs.mal, 5114)
    XCTAssertEqual(details?.seasons.first?.episodes.first?.id, EpisodeID(provider: .anime365, integerValue: 100))
    XCTAssertEqual(details?.seasons.first?.episodes.first?.title, "Episode One")
  }

  func testEmptyEpisodesProduceNoSeasons() {
    let details = Anime365Mapper.details(from: seriesFixture(), episodes: [])
    XCTAssertEqual(details?.seasons, [])
  }

  func testMalformedPosterURLBecomesNil() {
    let series = Series(id: 1, posterUrl: "not a url", posterUrlSmall: "")
    let details = Anime365Mapper.details(from: series, episodes: [])
    XCTAssertNil(details?.artwork.medium)
  }

  func testVideoUrlsMapToPlaybackFiles() {
    let video = Video(id: 9, urlList: ["https://cdn.test/v.mp4", "https://cdn.test/v2.mp4"])
    let files = Anime365Mapper.playbackFiles(from: video)
    XCTAssertEqual(files.count, 2)
    XCTAssertEqual(files.first?.httpURL, "https://cdn.test/v.mp4")
  }

  func testUnknownEpisodeWithoutTitleIsDropped() {
    let episode = Episode(id: 1, episodeInt: 1, episodeTitle: "  ")
    XCTAssertNil(Anime365Mapper.episode(from: episode))
  }
}

/// Scripted client returning canned envelopes per path.
private final class ScriptedAnimeClient: HTTPClient, @unchecked Sendable {
  private(set) var paths: [String] = []
  var seriesList: [Series] = []
  var seriesDetail: Series?
  var episodes: [Episode] = []
  var video: Video?

  func performRequest<T: Decodable>(
    with requestData: Endpoint,
    decodingType: T.Type
  ) async throws -> T {
    paths.append(requestData.path)
    switch requestData.path {
    case "/series":
      return Envelope(data: seriesList) as! T
    case "/series/42":
      return Envelope(data: seriesDetail ?? Series(id: 42)) as! T
    case "/episodes":
      return Envelope(data: episodes) as! T
    case "/videos/100":
      return Envelope(data: video ?? Video(id: 100)) as! T
    default:
      throw APIError.notFound
    }
  }
}

final class Anime365AdapterTests: XCTestCase {
  func testCatalogMapsSeriesAndSlicesByOffset() async throws {
    let client = ScriptedAnimeClient()
    client.seriesList = (1...120).map { Series(id: $0, year: 2000 + $0, typeTitle: "Anime") }
    let adapter = Anime365CatalogAdapter(client: client, pageSize: 50)

    let page1 = try await adapter.mediaSummaries(query: MediaQuery(offset: 0), forceRefresh: false)
    XCTAssertEqual(page1.items.count, 50)
    XCTAssertTrue(page1.hasMore)

    let page2 = try await adapter.mediaSummaries(query: MediaQuery(offset: 50), forceRefresh: false)
    XCTAssertEqual(page2.items.first?.id, ContentID(provider: .anime365, integerValue: 51))
    XCTAssertEqual(page2.items.count, 50)
  }

  func testDetailsCombineSeriesAndEpisodes() async throws {
    let client = ScriptedAnimeClient()
    client.seriesDetail = Series(id: 42, myAnimeListId: 5114, titles: ["ru": "Нана"])
    client.episodes = [
      Episode(id: 100, seriesId: 42, episodeFull: "S1E1", episodeInt: 1, episodeTitle: "One")
    ]
    let adapter = Anime365CatalogAdapter(client: client)

    let details = try await adapter.mediaDetails(
      contentID: ContentID(provider: .anime365, integerValue: 42)!)
    XCTAssertEqual(details.localizedTitle, "Нана")
    XCTAssertEqual(details.seasons.first?.episodes.first?.title, "One")
  }

  func testForeignContentIDRejected() async {
    let adapter = Anime365CatalogAdapter(client: ScriptedAnimeClient())
    do {
      _ = try await adapter.mediaDetails(contentID: ContentID(provider: .kinoPub, integerValue: 1)!)
      XCTFail("expected rejection")
    } catch let MediaError.invalidContent(id) {
      XCTAssertEqual(id.provider, .kinoPub)
    } catch {
      XCTFail("unexpected \(error)")
    }
  }

  func testPlaybackMapsFirstVideoURL() async throws {
    let client = ScriptedAnimeClient()
    client.video = Video(id: 100, urlList: ["https://cdn.test/master.mp4"])
    let adapter = Anime365PlaybackAdapter(client: client)

    let source = try await adapter.playbackSource(
      for: ContentID(provider: .anime365, integerValue: 42)!,
      episode: EpisodeID(provider: .anime365, integerValue: 100)!,
      translation: nil)
    XCTAssertEqual(source.url.absoluteString, "https://cdn.test/master.mp4")
    XCTAssertTrue(source.isRemote)
  }

  func testNotFoundMapsToTransportError() async {
    let adapter = Anime365CatalogAdapter(client: ScriptedAnimeClient())
    do {
      _ = try await adapter.mediaDetails(contentID: ContentID(provider: .anime365, integerValue: 999)!)
      XCTFail("expected error")
    } catch let MediaError.transport(error) {
      guard case .httpStatus(404) = error else {
        return XCTFail("expected 404, got \(error)")
      }
    } catch {
      XCTFail("unexpected \(error)")
    }
  }
}
