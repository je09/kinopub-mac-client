import Foundation
import XCTest
import KinoPubBackend
import KinoPubData
import KinoPubDomain
@testable import KinoPub

/// End-to-end episode-card display through `MediaItemModel`: per-season IMDb rating badges and
/// IMDb stills/titles keyed by the entry's GLOBAL episode position. Regression: a plain (non-
/// franchise) multi-season series previously looked up its own season-local episode number as a
/// global position, so S2+ cards showed season 1's stills/titles.
@MainActor
final class EpisodeRatingsDisplayTests: XCTestCase {

  func testLongSeriesEpisodeCardsShowRatingsAndGlobalPositionStills() async {
    let deps = AppDependencies.preview()
    let media = deps.featureFactories.media

    let details = KinoPubMediaMapper.mapDetails(seriesDTO(seasons: 3, episodesPerSeason: 5))!
    let ratings: [EpisodeRatingKey: Double] = Dictionary(
      uniqueKeysWithValues: (1...3).flatMap { season in
        (1...5).map { EpisodeRatingKey(season: season, episode: $0) }
      }
      .enumerated()
      .map { ($0.element, 9.0 - Double($0.offset) * 0.1) })
    let metadata: [Int: IMDbEpisodeInfo] = Dictionary(uniqueKeysWithValues: (1...15).map {
      ($0, IMDbEpisodeInfo(title: "Episode \($0)", durationSeconds: 1440, imageURL: URL(string: "https://img.example/\($0).jpg")))
    })

    let model = MediaItemModel(
      mediaItemId: 42,
      detailsLoader: { _ in details },
      recommendationsRepository: StubRecommendations(),
      downloadManager: media.downloadManager,
      linkProvider: RouteLinkProvider(),
      errorHandler: deps.errorHandler,
      libraryState: media.libraryState,
      localProgressStore: media.localProgressStore,
      seasonDownloadManager: media.seasonDownloadManager,
      episodeRatingsService: StubRatingsService(ratings: ratings),
      extrasService: media.extrasService,
      episodesProvider: StubEpisodesProvider(metadata: metadata),
      creditsProvider: StubCreditsProvider(cast: [], directors: []),
      preferences: media.preferences)

    model.setEpisodeRatingsVisible(true)
    model.fetchData()
    await waitUntil { model.itemLoaded && !model.episodeRatings.isEmpty }

    // Season 3, episode 1 → local (3,1). IMDb global position = 5 (S1) + 5 (S2) + 1 = 11.
    let displays = model.episodeDisplays(in: 3)
    let first = displays[0]
    XCTAssertEqual(first.imdbRating, ratings[.init(season: 3, episode: 1)])
    XCTAssertEqual(first.title, "Episode 11", "S3E1 must use the global-position IMDb title, not S1's")
    XCTAssertEqual(first.thumbnail, "https://img.example/11.jpg")
    // Ratings are per-season keys: S1's first episode never leaks into S3.
    XCTAssertEqual(displays[4].imdbRating, ratings[.init(season: 3, episode: 5)])
  }

  /// Regression: IMDb entries past the 250-episode paging cap (verified on tt0388629) file every
  /// episode under season "1" with a continuous episode number, while kino.pub splits the same run
  /// into real seasons. The direct `(season, episode)` key then misses for every season past the
  /// first, so the badge must fall back to the global IMDb position.
  func testFlattenedIMDbSeasonRatingsResolveByGlobalPosition() async {
    let deps = AppDependencies.preview()
    let media = deps.featureFactories.media

    // 3 local seasons × 5 episodes; IMDb reports one season with positions 1...15.
    let details = KinoPubMediaMapper.mapDetails(seriesDTO(seasons: 3, episodesPerSeason: 5))!
    let ratings: [EpisodeRatingKey: Double] = Dictionary(
      uniqueKeysWithValues: (1...15).map { (EpisodeRatingKey(season: 1, episode: $0), 9.0 - Double($0) * 0.1) })

    let model = MediaItemModel(
      mediaItemId: 42,
      detailsLoader: { _ in details },
      recommendationsRepository: StubRecommendations(),
      downloadManager: media.downloadManager,
      linkProvider: RouteLinkProvider(),
      errorHandler: deps.errorHandler,
      libraryState: media.libraryState,
      localProgressStore: media.localProgressStore,
      seasonDownloadManager: media.seasonDownloadManager,
      episodeRatingsService: StubRatingsService(ratings: ratings),
      extrasService: media.extrasService,
      episodesProvider: StubEpisodesProvider(metadata: [:]),
      creditsProvider: StubCreditsProvider(cast: [], directors: []),
      preferences: media.preferences)

    model.setEpisodeRatingsVisible(true)
    model.fetchData()
    await waitUntil { model.itemLoaded && !model.episodeRatings.isEmpty }

    // Season 1 hits the direct key; seasons 2 and 3 only resolve via the global position.
    XCTAssertEqual(model.episodeDisplays(in: 1)[0].imdbRating, ratings[.init(season: 1, episode: 1)])
    XCTAssertEqual(model.episodeDisplays(in: 2)[0].imdbRating, ratings[.init(season: 1, episode: 6)])
    XCTAssertEqual(model.episodeDisplays(in: 3)[4].imdbRating, ratings[.init(season: 1, episode: 15)])
    XCTAssertTrue(
      model.episodeDisplays(in: 3).allSatisfy { $0.imdbRating != nil },
      "every S3 card must carry a rating; the flattened-season fallback covers the whole season")
  }

  func testToggleOffHidesRatingsButKeepsData() async {
    let deps = AppDependencies.preview()
    let media = deps.featureFactories.media
    let details = KinoPubMediaMapper.mapDetails(seriesDTO(seasons: 1, episodesPerSeason: 3))!
    let ratings: [EpisodeRatingKey: Double] = [
      .init(season: 1, episode: 1): 8.4,
      .init(season: 1, episode: 2): 7.9,
      .init(season: 1, episode: 3): 8.1,
    ]
    let metadata: [Int: IMDbEpisodeInfo] = (1...3).reduce(into: [:]) {
      $0[$1] = IMDbEpisodeInfo(title: "Episode \($1)", durationSeconds: 1440, imageURL: nil)
    }

    let model = MediaItemModel(
      mediaItemId: 42,
      detailsLoader: { _ in details },
      recommendationsRepository: StubRecommendations(),
      downloadManager: media.downloadManager,
      linkProvider: RouteLinkProvider(),
      errorHandler: deps.errorHandler,
      libraryState: media.libraryState,
      localProgressStore: media.localProgressStore,
      seasonDownloadManager: media.seasonDownloadManager,
      episodeRatingsService: StubRatingsService(ratings: ratings),
      extrasService: media.extrasService,
      episodesProvider: StubEpisodesProvider(metadata: metadata),
      creditsProvider: StubCreditsProvider(cast: [], directors: []),
      preferences: media.preferences)

    // Data loads regardless of the toggle (cached across sessions); the badge is display-gated.
    model.fetchData()
    await waitUntil { model.itemLoaded && !model.episodeRatings.isEmpty }

    model.setEpisodeRatingsVisible(false)
    XCTAssertTrue(model.episodeDisplays(in: 1).allSatisfy { $0.imdbRating == nil })
    XCTAssertFalse(model.episodeRatings.isEmpty, "toggling off must not discard the cached data")

    // Toggling back on flips the same data back on with no network round trip.
    model.setEpisodeRatingsVisible(true)
    XCTAssertEqual(model.episodeDisplays(in: 1)[0].imdbRating, 8.4)
  }

  func testCastNamesCollapseDuplicateCredits() {
    let deps = AppDependencies.preview()
    let media = deps.featureFactories.media
    let details = KinoPubMediaMapper.mapDetails(seriesDTO(seasons: 1, episodesPerSeason: 1))!
    let model = MediaItemModel(
      mediaItemId: 42,
      detailsLoader: { _ in details },
      recommendationsRepository: StubRecommendations(),
      downloadManager: media.downloadManager,
      linkProvider: RouteLinkProvider(),
      errorHandler: deps.errorHandler,
      libraryState: media.libraryState,
      localProgressStore: media.localProgressStore,
      seasonDownloadManager: media.seasonDownloadManager,
      episodeRatingsService: StubRatingsService(ratings: [:]),
      extrasService: media.extrasService,
      creditsProvider: StubCreditsProvider(cast: ["Anna Akana", "Anna Akana", "Bob"]),
      preferences: media.preferences)
    model.injectDetails(details)
    model.fetchData()
    // (fetch resolves enrichment; the credits provider is the flag-bearer for the dedup assert)
    _ = model.castNames
    XCTAssertEqual(model.castNames, ["Anna Akana", "Bob"])
    XCTAssertEqual(model.directorNames, [])
  }

  // MARK: - Helpers

  private func waitUntil(_ condition: () -> Bool) async {
    for _ in 0..<400 where !condition() {
      try? await Task.sleep(nanoseconds: 10_000_000)
    }
  }

  /// kino.pub series DTO with contiguous episodes across seasons and a native IMDb id.
  private func seriesDTO(seasons: Int, episodesPerSeason: Int) -> MediaItem {
    let seasonJSON = (1...seasons).map { season -> [String: Any] in
      let episodes = (1...episodesPerSeason).map { ep -> [String: Any] in
        [
          "id": (season - 1) * 100 + ep,
          "title": "S\(season)E\(ep)",
          "thumbnail": "https://img.example/thumb-\(season)-\(ep).jpg",
          "duration": 1440,
          "tracks": 1,
          "number": ep,
          "ac3": 0,
          "audios": [],
          "watched": 0,
          "watching": ["status": 0, "time": 0],
          "subtitles": [],
          "files": [],
        ]
      }
      return [
        "id": season,
        "title": "Season \(season)",
        "number": season,
        "watching": ["status": 0],
        "episodes": episodes,
      ]
    }
    let json: [String: Any] = [
      "id": 42, "type": "series", "subtype": "series", "title": "Long Series",
      "year": 2020, "cast": "Anna Akana, Bob", "director": "",
      "genres": [["id": 1, "title": "Drama"]], "countries": [],
      "voice": NSNull(), "duration": ["average": 0, "total": 90000], "langs": 0, "quality": 1080,
      "plot": "Plot", "imdb": 424242, "imdb_rating": 8.5, "imdb_votes": 0,
      "kinopoisk": NSNull(), "kinopoisk_rating": 8.3, "kinopoisk_votes": 0,
      "rating": 0, "rating_votes": 0, "rating_percentage": 0, "views": 1, "comments": 0,
      "posters": ["small": "", "medium": "", "big": "", "wide": ""],
      "trailer": NSNull(), "finished": true, "advert": false, "poor_quality": false,
      "created_at": NSNull(), "updated_at": NSNull(), "in_watchlist": false, "subscribed": NSNull(),
      "ac3": 0, "bookmarks": NSNull(), "seasons": seasonJSON, "videos": NSNull(), "skeleton": false,
    ]
    let data = try! JSONSerialization.data(withJSONObject: json)
    return try! JSONDecoder().decode(MediaItem.self, from: data)
  }
}

// MARK: - Stubs

private struct StubRatingsService: EpisodeRatingsService {
  let ratings: [EpisodeRatingKey: Double]
  func ratings(imdbID: String) async throws -> [EpisodeRatingKey: Double] { ratings }
}

private struct StubEpisodesProvider: IMDbEpisodesProviding {
  let metadata: [Int: IMDbEpisodeInfo]
  func episodeMetadata(imdbID: String) async -> [Int: IMDbEpisodeInfo] { metadata }
}

private struct StubCreditsProvider: IMDbCreditsProviding {
  var cast: [String] = []
  var directors: [String] = []
  func credits(imdbID: String) async -> IMDbCredits { IMDbCredits(cast: cast, directors: directors) }
}

private struct StubRecommendations: RecommendationRepository {
  func related(to item: MediaSummary) async throws -> [MediaSummary] { [] }
  func moreLike(
    item: MediaSummary,
    director: String?,
    actor: String?
  ) async throws -> (director: [MediaSummary], actor: [MediaSummary]) { ([], []) }
}