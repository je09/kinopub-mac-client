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
      links: [SeriesLink(title: "MyAnimeList", url: "https://myanimelist.net/anime/5114")])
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
final class ScriptedAnimeClient: HTTPClient, @unchecked Sendable {
  private(set) var paths: [String] = []
  var seriesList: [Series] = []
  var seriesDetail: Series?
  var episodes: [Episode] = []
  var video: Video?
  var translations: [Anime365Backend.Translation] = []
  var embedData: Data?

  func performRawRequest(with requestData: Endpoint) async throws -> Data {
    Data()
  }

  func performRequest<T: Decodable>(
    with requestData: Endpoint,
    decodingType: T.Type
  ) async throws -> T {
    paths.append(requestData.path)
    switch requestData.path {
    case "/series", "/series/favorites":
      return Envelope(data: seriesList) as! T
    case "/series/42":
      return Envelope(data: seriesDetail ?? Series(id: 42)) as! T
    case "/episodes":
      return Envelope(data: episodes) as! T
    case "/videos/100":
      return Envelope(data: video ?? Video(id: 100)) as! T
    case "/translations":
      return Envelope(data: translations) as! T
    case let path where path.hasPrefix("/episodes/"):
      return Envelope(data: Episode(id: 100, translations: translations)) as! T
    case let path where path.hasPrefix("/translations/embed/"):
      return try JSONDecoder().decode(Envelope<GenericData>.self, from: embedData ?? Data())
        as! T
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

  func testPlaybackMapsFirstActiveTranslationEmbedURL() async throws {
    let client = ScriptedAnimeClient()
    client.translations = [
      Anime365Backend.Translation(id: 7, isActive: 0, type: "raw", typeLang: "ja", episodeId: 100),
      Anime365Backend.Translation(id: 8, isActive: 1, type: "voiceRu", typeLang: "ru", episodeId: 100),
    ]
    client.embedData = #"{"data": {"video": {"urlList": ["https://cdn.test/master.mp4"]}}}"#.data(using: .utf8)
    let adapter = Anime365PlaybackAdapter(client: client)

    let source = try await adapter.playbackSource(
      for: ContentID(provider: .anime365, integerValue: 42)!,
      episode: EpisodeID(provider: .anime365, integerValue: 100)!,
      translation: nil)
    XCTAssertEqual(source.url.absoluteString, "https://cdn.test/master.mp4")
    XCTAssertTrue(source.isRemote)
    XCTAssertEqual(client.paths.filter { $0.contains("embed") }.count, 1)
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

  // Downloads: the live embed carries a `download` list ({height, url}); the direct files must
  // come out height-labelled and ahead of the stream URLs (which the player prefers).
  func testDownloadableFilesPreferDownloadListWithHeights() throws {
    let payload = try JSONDecoder().decode(
      GenericData.self,
      from: #"""
      {"stream": [{"height": 1080, "urls": ["https://cdn.test/master.m3u8"]}],
       "download": [
         {"height": 1080, "url": "https://cdn.test/fullhd.mp4"},
         {"height": 720, "url": "https://cdn.test/hd.mp4"}
       ]}
      """#.data(using: .utf8)!)

    let files = Anime365PlaybackAdapter.downloadableFiles(from: payload)

    XCTAssertEqual(files.count, 2)
    XCTAssertEqual(files.first?.httpURL, "https://cdn.test/fullhd.mp4")
    XCTAssertEqual(files.first?.quality, "1080p")
    XCTAssertEqual(files.last?.quality, "720p")
  }

  func testDownloadableFilesFallBackToStreamWhenNoDownloadList() throws {
    let payload = try JSONDecoder().decode(
      GenericData.self,
      from: #"""
      {"stream": [{"height": 1080, "urls": ["https://cdn.test/a.mp4", "https://cdn.test/b.mp4"]}]}
      """#.data(using: .utf8)!)

    let files = Anime365PlaybackAdapter.downloadableFiles(from: payload)

    // No explicit download list: the stream URLs are the only files, so the fallback serves them.
    XCTAssertEqual(files.count, 1)
    XCTAssertEqual(files.first?.httpURL, "https://cdn.test/a.mp4")
  }

  // The whole download flow: episode -> default translation -> embed -> direct file list.
  func testDownloadOptionsResolveEpisodeRenditions() async throws {
    let client = ScriptedAnimeClient()
    client.translations = [
      Anime365Backend.Translation(id: 7, isActive: 1, type: "voiceRu", typeLang: "ru", episodeId: 100),
    ]
    client.embedData = #"""
    {"data": {"download": [{"height": 1080, "url": "https://cdn.test/fullhd.mp4"}]}}
    """#.data(using: .utf8)
    let adapter = Anime365PlaybackAdapter(client: client)

    let files = try await adapter.downloadOptions(
      for: ContentID(provider: .anime365, integerValue: 42)!,
      episode: EpisodeID(provider: .anime365, integerValue: 100)!)

    XCTAssertEqual(files.count, 1)
    XCTAssertEqual(files.first?.httpURL, "https://cdn.test/fullhd.mp4")
    XCTAssertEqual(files.first?.quality, "1080p")
  }
}

// MARK: - Live-shape fixture (verified against smotret-anime.com)

final class LiveShapeDecodingTests: XCTestCase {
  /// A real /series item shape: links is an ARRAY, scores are STRINGS.
  private let liveJSON = Data("""
  {"data": [{
    "id": 8868, "aniDbId": 3468, "animeNewsNetworkId": 6236, "fansubsId": 2022,
    "imdbId": 0, "worldArtId": 5013, "isActive": 1, "isAiring": 0, "isHentai": 0,
    "links": [{"title": "MyAnimeList", "url": "https://myanimelist.net/anime/918"},
              {"title": "AniList", "url": "https://anilist.co/anime/918"}],
    "myAnimeListId": 918, "anilistId": 918,
    "myAnimeListScore": "8.93", "worldArtScore": "9.0561", "worldArtTopPlace": 12,
    "numberOfEpisodes": 201, "season": "Весна 2006", "year": 2006,
    "type": "tv", "typeTitle": "ТВ сериал",
    "genres": [{"id": 1, "title": "Экшен", "url": "https://smotret-anime.com/anime/genres/1"},
               {"id": 4, "title": "Комедия", "url": "https://smotret-anime.com/anime/genres/4"}],
    "descriptions": [{"source": "shikimori.me", "value": "Жить в феодальной Японии непросто..."}],
    "titles": {"ru": "Гинтама", "original": "Gintama"},
    "posterUrl": "https://smotret-anime.com/posters/8868.jpg",
    "posterUrlSmall": "https://smotret-anime.com/posters/8868.small.jpg"
  }]}
  """.utf8)

  func testLiveSeriesShapeDecodesTolerantly() throws {
    let envelope = try JSONDecoder().decode(ListEnvelope<Series>.self, from: liveJSON)
    let series = try XCTUnwrap(envelope.data.first)

    XCTAssertEqual(series.id, 8868)
    XCTAssertEqual(series.myAnimeListId, 918)
    XCTAssertEqual(series.anilistId, 918)
    XCTAssertEqual(series.myAnimeListScore ?? 0, 8.93, accuracy: 0.001)
    XCTAssertEqual(series.worldArtScore ?? 0, 9.0561, accuracy: 0.001)
    XCTAssertEqual(series.year, 2006)
    XCTAssertEqual(series.titles?["ru"], "Гинтама")
    XCTAssertEqual(series.links?.count, 2)
    XCTAssertEqual(series.links?.first?.title, "MyAnimeList")
    XCTAssertEqual(series.genres?.map { $0.title }, ["Экшен", "Комедия"])
  }

  func testLiveShapeUsesRomajiKeyForOriginalTitle() throws {
    let series = Series(
      id: 165,
      year: 1998,
      titles: ["ru": "Идеальная грусть", "romaji": "Perfect Blue"])
    let details = try XCTUnwrap(Anime365Mapper.details(from: series, episodes: []))
    XCTAssertEqual(details.localizedTitle, "Идеальная грусть")
    XCTAssertEqual(details.originalTitle, "Perfect Blue")
  }

  func testSeasonNumberParsedFromTitle() {
    XCTAssertEqual(Anime365Mapper.seasonNumber(
      of: Series(id: 1, titles: ["ru": "Реинкарнация безработного 3 сезон"])), 3)
    XCTAssertEqual(Anime365Mapper.seasonNumber(
      of: Series(id: 2, titles: ["ru": "Безработного", "romaji": "Mushoku Tensei III"])), 3)
    XCTAssertEqual(Anime365Mapper.seasonNumber(
      of: Series(id: 3, titles: ["ru": "Безработного", "en": "Mushoku Tensei Season 2"])), 2)
    XCTAssertNil(Anime365Mapper.seasonNumber(
      of: Series(id: 4, titles: ["ru": "Гинтама"])))
  }

  func testLiveShapeMapsRealGenresAndPlot() throws {
    let envelope = try JSONDecoder().decode(ListEnvelope<Series>.self, from: liveJSON)
    let details = try XCTUnwrap(Anime365Mapper.details(from: envelope.data[0], episodes: []))
    XCTAssertEqual(details.metadata.genres, ["Экшен", "Комедия"])
    XCTAssertEqual(details.metadata.plot, "Жить в феодальной Японии непросто...")
  }

  func testLiveShapeMapsToDetailsWithBothExternalIDs() throws {
    let envelope = try JSONDecoder().decode(ListEnvelope<Series>.self, from: liveJSON)
    let details = try XCTUnwrap(Anime365Mapper.details(from: envelope.data[0], episodes: []))
    XCTAssertEqual(details.metadata.externalIDs.mal, 918)
    XCTAssertEqual(details.metadata.externalIDs.anilist, 918)
    XCTAssertEqual(details.metadata.year, 2006)
  }
}

// MARK: - Franchise season merge (the anime365 DB restarts part numbering)

final class Anime365FranchiseMergerTests: XCTestCase {
  func testSeasonMergeCombinesPartsContinuously() {
    // S1 part 1 (1..11) + part 2 (1..12) -> 1..23, no duplicates
    let part1 = makeSeriesDetails(id: 1, episodes: (1...11).map { makeEpisode(id: 100 + $0, number: $0) })
    let part2 = makeSeriesDetails(id: 2, episodes: (1...12).map { makeEpisode(id: 200 + $0, number: $0) })
    let merged = Anime365FranchiseMerger.merge(seriesDetails: [part1, part2])
    XCTAssertEqual(merged.map(\.number), Array(1...23))
    XCTAssertEqual(merged.map(\.id.integerValue), Array(101...111) + Array(201...212))
  }

  func testSeasonMergeSingleSeriesKeepsNumbers() {
    let s3 = makeSeriesDetails(id: 3, episodes: (1...7).map { makeEpisode(id: 300 + $0, number: $0) })
    let merged = Anime365FranchiseMerger.merge(seriesDetails: [s3])
    XCTAssertEqual(merged.map(\.number), Array(1...7))
  }

  func testSeasonMergeOffsetsMatchIMDbBlockSizes() {
    // S2 part 1 (1..12) + part 2 (1..12) -> 1..24 (the IMDb S2 block is 24..47)
    let p1 = makeSeriesDetails(id: 4, episodes: (1...12).map { makeEpisode(id: 400 + $0, number: $0) })
    let p2 = makeSeriesDetails(id: 5, episodes: (1...12).map { makeEpisode(id: 500 + $0, number: $0) })
    let merged = Anime365FranchiseMerger.merge(seriesDetails: [p1, p2])
    XCTAssertEqual(merged.count, 24)
    XCTAssertEqual(Set(merged.map(\.number)).count, 24, "numbers must be unique")
    XCTAssertEqual(merged.last?.number, 24)
  }

  // MARK: helpers

  fileprivate func makeEpisode(id: Int, number: Int) -> MediaEpisode {
    MediaEpisode(
      id: EpisodeID(provider: .anime365, integerValue: id)!,
      number: number,
      title: "Episode \(number)",
      durationSeconds: 1440)
  }

  fileprivate func makeSeriesDetails(id: Int, episodes: [MediaEpisode]) -> MediaDetails {
    MediaDetails(
      contentID: ContentID(provider: .anime365, integerValue: id)!,
      kind: .serial,
      localizedTitle: "Title \(id)",
      originalTitle: "Title \(id)",
      artwork: MediaArtwork(small: nil, medium: nil, large: nil, wide: nil),
      metadata: MediaMetadata(year: 2021, genres: [], countries: []),
      trailerURL: nil,
      trailerEpisodeID: nil,
      seasons: [MediaSeason(id: id, number: 1, title: "", episodes: episodes)],
      videos: [],
      isInWatchlist: false,
      isSubscribed: false,
      bookmarkFolderIDs: [])
  }
}

// MARK: - Metadata durations from the translations

extension Anime365MapperTests {
  func testDetailsFillsAverageAndTotalDurations() {
    let series = Series(id: 1, myAnimeListId: 5114, titles: ["ru": "Нана"])
    let episodes = [
      Episode(id: 10, episodeInt: 1, episodeType: "tv"),
      Episode(id: 11, episodeInt: 2, episodeType: "tv"),
      Episode(id: 12, episodeInt: 3, episodeType: "tv"),
    ]
    let durations: [Int: TimeInterval] = [10: 1200, 11: 1800, 12: 1800]
    let details = Anime365Mapper.details(from: series, episodes: episodes, durationsByEpisode: durations)
    XCTAssertEqual(details?.metadata.averageDurationSeconds ?? -1, 1600, accuracy: 0.01)
    XCTAssertEqual(details?.metadata.durationSeconds ?? -1, 4800, accuracy: 0.01)
  }
}

// MARK: - Watched state from the animelist count

extension Anime365MapperTests {
  func testDetailsMarksFirstNEpisodeWatchedFromCount() {
    let series = Series(id: 1, myAnimeListId: 5114, titles: ["ru": "Нана"])
    let episodes = (1...4).map {
      Episode(id: 100 + $0, episodeFull: "\($0) серия", episodeInt: Double($0), episodeType: "tv")
    }
    let details = Anime365Mapper.details(from: series, episodes: episodes, watchedCount: 2)
    let result = details?.seasons.first?.episodes ?? []
    XCTAssertEqual(result.map(\.watched), [true, true, false, false])
  }

  func testDetailsWithNilCountMarksNothingWatched() {
    let series = Series(id: 1, myAnimeListId: 5114, titles: ["ru": "Нана"])
    let episodes = (1...3).map {
      Episode(id: 200 + $0, episodeFull: "\($0) серия", episodeInt: Double($0), episodeType: "tv")
    }
    let details = Anime365Mapper.details(from: series, episodes: episodes)
    let result = details?.seasons.first?.episodes ?? []
    XCTAssertTrue(result.allSatisfy { !$0.watched })
  }
}

// MARK: - Franchise adapter: provider gate + neutral mapping

final class Anime365FranchiseAdapterTests: XCTestCase {
  func testFranchiseIsEmptyForNonAnime365Content() async {
    let client = ScriptedAnimeClient()
    let watching = Anime365WatchingRepository(
      client: client, siteClient: client, animelist: Anime365AnimelistRepository(siteClient: client))
    let catalog = Anime365CatalogAdapter(client: client)
    let adapter = Anime365FranchiseAdapter(watching: watching, catalog: catalog)
    // A kino.pub content id must never resolve an anime365 chain (id spaces overlap).
    let kinoID = ContentID(provider: .kinoPub, integerValue: 20930)!
    let seasons = await adapter.franchise(for: kinoID)
    XCTAssertTrue(seasons.isEmpty)
    XCTAssertTrue(client.paths.isEmpty, "no anime365 requests for a non-anime365 id")
  }
}
