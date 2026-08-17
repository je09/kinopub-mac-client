import Foundation
import XCTest
import KinoPubDomain
@testable import KinoPub

/// A signed-out secondary provider (Anime365) must contribute nothing to any shared surface:
/// no search results, no home shelves, no watching rows, and no locally-stored entries resolved
/// back into summaries. The gate is read per call, so connecting the provider in Settings takes
/// effect without a relaunch.
@MainActor
final class ProviderGateTests: XCTestCase {

  // MARK: - Search

  func testSignedOutProviderContributesNoSearchResults() async throws {
    let gate = ProviderGate { _ in false }
    let repository = GatedSearchRepository(
      wrapping: StubSearchRepository(items: [summary(id: 1, provider: .anime365)]),
      providerID: .anime365,
      gate: gate)

    let page = try await repository.search(query: "frieren", field: .title, page: nil)
    XCTAssertTrue(page.items.isEmpty)
    let genres = try await repository.genres()
    XCTAssertTrue(genres.isEmpty)
  }

  func testSignedInProviderContributesSearchResults() async throws {
    let gate = ProviderGate { _ in true }
    let repository = GatedSearchRepository(
      wrapping: StubSearchRepository(items: [summary(id: 1, provider: .anime365)]),
      providerID: .anime365,
      gate: gate)

    let page = try await repository.search(query: "frieren", field: .title, page: nil)
    XCTAssertEqual(page.items.count, 1)
  }

  /// The gate is consulted on every call, not captured once at composition.
  func testGateIsReReadPerCall() async throws {
    let box = AuthorizedBox(value: false)
    let repository = GatedSearchRepository(
      wrapping: StubSearchRepository(items: [summary(id: 1, provider: .anime365)]),
      providerID: .anime365,
      gate: ProviderGate { _ in await box.value })

    var page = try await repository.search(query: "frieren", field: .title, page: nil)
    XCTAssertTrue(page.items.isEmpty, "signed out contributes nothing")

    await box.set(true)
    page = try await repository.search(query: "frieren", field: .title, page: nil)
    XCTAssertEqual(page.items.count, 1, "connecting the provider must apply without a relaunch")
  }

  func testAggregatedSearchKeepsPrimaryProviderWhenSecondaryIsSignedOut() async throws {
    let repository = AggregatingSearchRepository(
      providers: [
        StubSearchRepository(items: [summary(id: 1, provider: .kinoPub)]),
        GatedSearchRepository(
          wrapping: StubSearchRepository(items: [summary(id: 2, provider: .anime365)]),
          providerID: .anime365,
          gate: ProviderGate { _ in false }),
      ],
      currentRanking: { ProviderRanking(order: [.kinoPub, .anime365]) })

    let page = try await repository.search(query: "any", field: .title, page: nil)
    XCTAssertEqual(page.items.map(\.id.provider), [.kinoPub])
  }

  // MARK: - Home feed

  func testSignedOutProviderContributesNoHomeShelfItems() async throws {
    let kinoItems = (1...3).map { summary(id: $0, provider: .kinoPub) }
    let repository = MergedHomeFeedRepository(
      kino: StubHomeFeed(items: kinoItems),
      anime365: StubSecondaryHomeFeed(items: [summary(id: 99, provider: .anime365)]),
      isAnime365Authorized: { false })

    let feed = try await repository.home(forceRefresh: false)
    let ids = feed.shelves.flatMap { $0.items.map(\.id.provider) }
    XCTAssertFalse(ids.contains(.anime365))
    XCTAssertEqual(feed.shelves.first?.items.count, 3, "the primary shelf is untouched")
  }

  func testSignedInProviderContributesHomeShelfItems() async throws {
    let repository = MergedHomeFeedRepository(
      kino: StubHomeFeed(items: [summary(id: 1, provider: .kinoPub)]),
      anime365: StubSecondaryHomeFeed(items: [summary(id: 99, provider: .anime365)]),
      isAnime365Authorized: { true })

    let feed = try await repository.home(forceRefresh: false)
    let providers = feed.shelves.flatMap { $0.items.map(\.id.provider) }
    XCTAssertTrue(providers.contains(.anime365))
  }

  // MARK: - Watching

  func testSignedOutProviderContributesNoWatchingRows() async throws {
    let repository = MergedWatchingRepository(
      kino: StubWatching(entries: [watchingEntry(id: 1, provider: .kinoPub)]),
      anime365: StubWatching(entries: [watchingEntry(id: 2, provider: .anime365)]),
      isAnime365Authorized: { false })

    let serials = try await repository.serials()
    XCTAssertEqual(serials.map(\.contentID.provider), [.kinoPub])
  }

  func testSignedInProviderContributesWatchingRows() async throws {
    let repository = MergedWatchingRepository(
      kino: StubWatching(entries: [watchingEntry(id: 1, provider: .kinoPub)]),
      anime365: StubWatching(entries: [watchingEntry(id: 2, provider: .anime365)]),
      isAnime365Authorized: { true })

    let serials = try await repository.serials()
    XCTAssertEqual(serials.map(\.contentID.provider), [.kinoPub, .anime365])
  }

  // MARK: - Franchise

  func testSignedOutProviderResolvesNoFranchise() async {
    let provider = GatedFranchiseProvider(
      wrapping: StubFranchise(seasons: [FranchiseSeason(number: 1, episodeCount: 12, contentID: contentID(1, .anime365))]),
      providerID: .anime365,
      gate: ProviderGate { _ in false })

    let seasons = await provider.franchise(for: contentID(1, .anime365))
    XCTAssertTrue(seasons.isEmpty)
  }

  // MARK: - Fixtures

  private func contentID(_ id: Int, _ provider: ProviderID) -> ContentID {
    ContentID(provider: provider, integerValue: id)!
  }

  private func summary(id: Int, provider: ProviderID) -> MediaSummary {
    MediaSummary(
      id: contentID(id, provider),
      title: "Title \(id)",
      year: 2024,
      type: "serial",
      cast: "",
      director: "",
      genres: [],
      posters: PosterSet(small: "", medium: ""))!
  }

  private func watchingEntry(id: Int, provider: ProviderID) -> WatchingEntry {
    WatchingEntry(
      contentID: contentID(id, provider),
      kind: .serial,
      localizedTitle: "Title \(id)",
      originalTitle: "Title \(id)")
  }
}

// MARK: - Stubs

private actor AuthorizedBox {
  var value: Bool
  init(value: Bool) { self.value = value }
  func set(_ newValue: Bool) { value = newValue }
}

private nonisolated struct StubSearchRepository: SearchRepository {
  let items: [MediaSummary]
  func search(query: String, field: SearchField, page: Int?) async throws -> Page<MediaSummary> {
    Page(items: items, total: items.count, current: page ?? 1, perPage: 50)
  }
  func filter(_ query: CatalogQuery, page: Int?) async throws -> Page<MediaSummary> {
    Page(items: items, total: items.count, current: page ?? 1, perPage: 50)
  }
  func genres() async throws -> [Genre] { [Genre(id: 1, title: "Drama")].compactMap { $0 } }
}

private nonisolated struct StubHomeFeed: HomeFeedRepository {
  let items: [MediaSummary]
  func home(forceRefresh: Bool) async throws -> HomeFeed {
    HomeFeed(
      shelves: [HomeShelf(title: "New", items: items, ranked: false, category: .serial)],
      hero: [])
  }
}

private nonisolated struct StubSecondaryHomeFeed: SecondaryHomeFeedProviding {
  let items: [MediaSummary]
  func currentYearReleases(year: Int, limit: Int, forceRefresh: Bool) async throws -> [MediaSummary] {
    items
  }
}

private nonisolated struct StubWatching: WatchingRepository {
  let entries: [WatchingEntry]
  func serials() async throws -> [WatchingEntry] { entries }
  func movies() async throws -> [WatchingEntry] { [] }
}

private nonisolated struct StubFranchise: FranchiseProviding {
  let seasons: [FranchiseSeason]
  func franchise(for contentID: ContentID) async -> [FranchiseSeason] { seasons }
  func seasonDetails(contentID: ContentID, season: FranchiseSeason) async -> MediaDetails? { nil }
}
