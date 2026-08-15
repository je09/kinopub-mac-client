import XCTest
@testable import KinoPubDomain

final class MediaDomainTests: XCTestCase {
  func testArtworkPreferMediumCardURL() throws {
    let small = try XCTUnwrap(URL(string: "https://cdn.example/s.jpg"))
    let medium = try XCTUnwrap(URL(string: "https://cdn.example/m.jpg"))
    let artwork = MediaArtwork(small: small, medium: medium, large: nil, wide: nil)

    XCTAssertEqual(artwork.cardURL, medium)
  }

  func testKindClassifiesAnimeAsKnownKind() {
    XCTAssertEqual(MediaKind(rawType: "anime"), .anime)
    XCTAssertTrue(MediaKind(rawType: "anime").isSeries)
    XCTAssertEqual(MediaKind(rawType: "anime").rawValue, "anime")
  }

  func testKindClassifiesSeries() {
    XCTAssertTrue(MediaKind(rawType: "serial").isSeries)
    XCTAssertTrue(MediaKind(rawType: "tvshow").isSeries)
    XCTAssertFalse(MediaKind(rawType: "movie").isSeries)
    XCTAssertFalse(MediaKind(rawType: "concert").isSeries)
  }

  func testWatchProgressFractionAndFinished() {
    let progress = MediaWatchProgress(position: 50, duration: 100)
    XCTAssertEqual(progress.fraction, 0.5, accuracy: 0.001)
    XCTAssertFalse(progress.isFinished)

    let finished = MediaWatchProgress(position: 120, duration: 100)
    XCTAssertEqual(finished.fraction, 1.0, accuracy: 0.001)
    XCTAssertTrue(finished.isFinished)
  }

  func testEpisodeRetainsQualifiedIdentityAndTranslations() throws {
    let contentID = try XCTUnwrap(ContentID(provider: .anime365, integerValue: 8245))
    let episodeID = try XCTUnwrap(EpisodeID(provider: .anime365, integerValue: 100))
    let translationID = try XCTUnwrap(TranslationID(provider: .anime365, rawValue: "voice-1"))
    let details = MediaDetails(
      contentID: contentID,
      kind: MediaKind(rawType: "anime"),
      localizedTitle: "Семейка Аддамс",
      originalTitle: "Adams",
      artwork: MediaArtwork(small: nil, medium: nil, large: nil, wide: nil),
      metadata: MediaMetadata(year: 2020),
      seasons: [MediaSeason(
        id: 1,
        number: 1,
        title: "Season 1",
        episodes: [MediaEpisode(
          id: episodeID,
          number: 1,
          title: "Pilot",
          durationSeconds: 1_400,
          translations: [MediaTranslation(id: translationID, title: "Voice 1")])
        ])
      ])

    XCTAssertEqual(details.contentID, contentID)
    XCTAssertEqual(details.seasons.first?.episodes.first?.id, episodeID)
    XCTAssertEqual(details.seasons.first?.episodes.first?.translations.first?.id, translationID)
    XCTAssertEqual(details.metadata.year, 2020)
  }

  func testCatalogPageHasMore() {
    let page = CatalogPage<MediaSummary>(items: [], offset: 0, total: 10, hasMore: true)
    XCTAssertTrue(page.hasMore)
    XCTAssertEqual(page.offset, 0)
  }
}
