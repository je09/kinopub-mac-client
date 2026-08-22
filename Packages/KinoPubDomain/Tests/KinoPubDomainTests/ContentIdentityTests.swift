import XCTest
@testable import KinoPubDomain

final class ContentIdentityTests: XCTestCase {
  func testProviderIDNormalizesCaseAndWhitespace() {
    XCTAssertEqual(ProviderID(rawValue: "  Anime365 \n"), .anime365)
    XCTAssertNil(ProviderID(rawValue: " \n "))
  }

  func testSameRawValueFromDifferentProvidersDoesNotCollide() throws {
    let kinoPub = try XCTUnwrap(ContentID(provider: .kinoPub, rawValue: "123"))
    let anime365 = try XCTUnwrap(ContentID(provider: .anime365, rawValue: "123"))

    XCTAssertNotEqual(kinoPub, anime365)
    XCTAssertEqual(Set([kinoPub, anime365]).count, 2)
  }

  func testIntegerInitializerRejectsInvalidValues() {
    XCTAssertEqual(ContentID(provider: .kinoPub, integerValue: 42)?.rawValue, "42")
    XCTAssertNil(ContentID(provider: .kinoPub, integerValue: 0))
    XCTAssertNil(ContentID(provider: .kinoPub, integerValue: -1))
  }

  func testCodableRoundTripPreservesProviderQualification() throws {
    let original = try XCTUnwrap(ContentID(provider: .anime365, rawValue: "series/8245"))

    let encoded = try JSONEncoder().encode(original)
    let decoded = try JSONDecoder().decode(ContentID.self, from: encoded)

    XCTAssertEqual(decoded, original)
    XCTAssertEqual(decoded.description, "anime365:series/8245")
  }

  func testDistinctIdentityKindsShareProviderQualification() throws {
    let episode = try XCTUnwrap(EpisodeID(provider: .anime365, integerValue: 42))
    let translation = try XCTUnwrap(TranslationID(provider: .anime365, rawValue: "voice-42"))
    let folder = try XCTUnwrap(BookmarkFolderID(provider: .kinoPub, integerValue: 3))

    XCTAssertEqual(episode.description, "anime365:42")
    XCTAssertEqual(translation.description, "anime365:voice-42")
    XCTAssertEqual(folder.description, "kino.pub:3")
  }

  func testEpisodeIDCodableRoundTrip() throws {
    let value = try XCTUnwrap(EpisodeID(provider: .anime365, rawValue: "episode-slug"))

    let data = try JSONEncoder().encode(value)
    let decoded = try JSONDecoder().decode(EpisodeID.self, from: data)

    XCTAssertEqual(decoded, value)
  }

  func testDecoderRejectsEmptyValues() {
    let emptyProvider = Data(#"{"provider":" ","rawValue":"1"}"#.utf8)
    let emptyItem = Data(#"{"provider":"kino.pub","rawValue":" "}"#.utf8)

    XCTAssertThrowsError(try JSONDecoder().decode(ContentID.self, from: emptyProvider))
    XCTAssertThrowsError(try JSONDecoder().decode(ContentID.self, from: emptyItem))
  }
}

// MARK: - TitleIdentity / ProviderRanking / TitleMerger

final class TitleIdentityTests: XCTestCase {
  func testSameExternalIDIsEqualAcrossProviders() {
    let a = TitleIdentity(mal: 5114, anilist: nil, imdb: nil, normalizedTitle: "nana", year: 2006)
    let b = TitleIdentity(mal: 5114, anilist: nil, imdb: nil, normalizedTitle: "nana", year: nil)
    XCTAssertEqual(a, b)
  }

  func testTitleYearFallbackMatches() {
    let a = TitleIdentity(mal: nil, anilist: nil, imdb: nil, normalizedTitle: "naruto", year: 2002)
    let b = TitleIdentity(
      mal: nil, anilist: nil, imdb: nil,
      normalizedTitle: TitleIdentity.normalize(title: "Naruto"), year: 2002)
    XCTAssertEqual(a, b)
  }

  func testDifferentTitlesDoNotMatch() {
    let a = TitleIdentity(mal: nil, anilist: nil, imdb: nil, normalizedTitle: "a", year: 2000)
    let b = TitleIdentity(mal: nil, anilist: nil, imdb: nil, normalizedTitle: "b", year: 2000)
    XCTAssertNotEqual(a, b)
  }

  func testNormalizeCollapsesCaseAndWhitespace() {
    XCTAssertEqual(TitleIdentity.normalize(title: "  Steins;Gate  "), "steins;gate")
    XCTAssertEqual(TitleIdentity.normalize(title: "Attack   on Titan"), "attack on titan")
  }
}

final class ProviderRankingTests: XCTestCase {
  func testRankingOrdersProvidersAndKeepsUnrankedLast() {
    let ranking = ProviderRanking(order: [.kinoPub, .anime365])
    XCTAssertEqual(ranking.rank(.kinoPub), 0)
    XCTAssertEqual(ranking.rank(.anime365), 1)
    XCTAssertNil(ranking.rank(ProviderID(rawValue: "other")!))
    XCTAssertEqual(ranking.preferredProvider(in: [.anime365, .kinoPub]), .kinoPub)
    XCTAssertNil(ranking.preferredProvider(in: [ProviderID(rawValue: "other")!]))
  }
}

final class TitleMergerTests: XCTestCase {
  private func summary(_ provider: ProviderID, id: Int, title: String, year: Int) -> MediaSummary {
    MediaSummary(
      id: ContentID(provider: provider, rawValue: "\(id)")!,
      title: title,
      year: year,
      type: "serial",
      cast: "",
      director: "",
      genres: [],
      posters: PosterSet(small: "", medium: ""))!
  }

  func testDuplicateTitleKeepsHighestRankedProvider() async {
    let kino = summary(.kinoPub, id: 1, title: "Naruto", year: 2002)
    let anime = summary(.anime365, id: 2, title: "Naruto", year: 2002)
    let merged = await TitleMerger.merge([anime, kino], ranking: ProviderRanking(order: [.kinoPub, .anime365]))
    XCTAssertEqual(merged.map(\.id), [kino.id])
  }

  func testDistinctTitlesSurvive() async {
    let kino = summary(.kinoPub, id: 1, title: "A", year: 2000)
    let anime = summary(.anime365, id: 2, title: "B", year: 2001)
    let merged = await TitleMerger.merge([kino, anime], ranking: ProviderRanking(order: [.kinoPub, .anime365]))
    XCTAssertEqual(merged.count, 2)
  }

  func testFranchiseCollapsePicksSeasonOneBaseFromProvider() async {
    // The anime365 search lists the seasons with the newest first; the provider's watch order
    // knows the true base of season 1 (20930) — the collapse must pick it, not the first-seen.
    let s3 = summary(.anime365, id: 36866, title: "Реинкарнация безработного 3 сезон", year: 2025)
    let part2 = summary(.anime365, id: 24177, title: "Реинкарнация безработного. Часть 2", year: 2021)
    let base = summary(.anime365, id: 20930, title: "Реинкарнация безработного", year: 2021)
    let s2 = summary(.anime365, id: 25959, title: "Реинкарнация безработного 2 сезон", year: 2023)
    let franchise = FakeFranchise(seasons: [
      FranchiseSeason(number: 1, episodeCount: 23, contentID: ContentID(provider: .anime365, rawValue: "20930")!),
      FranchiseSeason(number: 2, episodeCount: 24, contentID: ContentID(provider: .anime365, rawValue: "25959")!),
      FranchiseSeason(number: 3, episodeCount: 14, contentID: ContentID(provider: .anime365, rawValue: "36866")!),
    ])
    let merged = await TitleMerger.merge(
      [s3, part2, base, s2],
      ranking: ProviderRanking(order: [.kinoPub, .anime365]),
      franchise: franchise)
    XCTAssertEqual(merged.map(\.id), [base.id])
  }

  func testFranchiseCollapseFallsBackWithoutProvider() async {
    let s3 = summary(.anime365, id: 36866, title: "Реинкарнация безработного 3 сезон", year: 2025)
    let base = summary(.anime365, id: 20930, title: "Реинкарнация безработного", year: 2021)
    let merged = await TitleMerger.merge([s3, base], ranking: ProviderRanking(order: [.kinoPub, .anime365]))
    XCTAssertEqual(merged.map(\.id), [s3.id], "first-seen fallback keeps the first result")
  }
}

/// Minimal FranchiseProviding stub: returns fixed seasons without any network.
private struct FakeFranchise: FranchiseProviding {
  let seasons: [FranchiseSeason]
  func franchise(for contentID: ContentID) async -> [FranchiseSeason] { seasons }
  func seasonDetails(contentID: ContentID, season: FranchiseSeason) async -> MediaDetails? { nil }
}
