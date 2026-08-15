import Foundation
import KinoPubBackend
import KinoPubDomain

/// kino.pub adapter for the provider-neutral Home feed. Fresh shelves, the popular feed and the
/// hero set (with trailer enrichment) are resolved here; the screen never sees transport DTOs.
public struct HomeFeedRepositoryAdapter: HomeFeedRepository {
  private let client: any HTTPClient

  public init(client: any HTTPClient) {
    self.client = client
  }

  public func home(forceRefresh: Bool) async throws -> HomeFeed {
    let shelves = try await freshShelves(forceRefresh: forceRefresh)
    let popular = (try? await popularItems(forceRefresh: forceRefresh)) ?? []
    let recent = try await recentEpisodes()
    let hero = try await buildHero(
      personalized: recent,
      general: popular.isEmpty ? shelves.flatMap(\.items) : popular)

    // A transient failure on the fresh shelves leaves Home with the skeleton state to retry later.
    guard !shelves.isEmpty else { throw HomeFeedError.empty }
    return HomeFeed(shelves: shelves, hero: hero)
  }

  // MARK: - Shelves

  private func freshShelves(forceRefresh: Bool) async throws -> [HomeShelf] {
    let specs = [
      (title: "New Movies", type: MediaType.movie),
      (title: "New Series", type: MediaType.serial),
    ]
    var shelves: [HomeShelf] = []
    for spec in specs {
      let response = try await client.performRequest(
        with: FilterItemsRequest(
          contentType: spec.type, genres: [], countries: [],
          year: nil, age: nil, sort: "created-"),
        decodingType: PaginatedData<MediaItem>.self,
        forceRefresh: forceRefresh)
      let items = response.items.compactMap(MediaSummaryMapper.map)
      if !items.isEmpty {
        shelves.append(HomeShelf(
          title: spec.title,
          items: items,
          ranked: false,
          category: spec.type == .serial ? .serial : .movie))
      }
    }
    return shelves
  }

  private func popularItems(forceRefresh: Bool) async throws -> [MediaSummary] {
    let response = try await client.performRequest(
      with: ShortcutItemsRequest(shortcut: .popular, contentType: .movie),
      decodingType: PaginatedData<MediaItem>.self,
      forceRefresh: forceRefresh)
    return response.items.compactMap(MediaSummaryMapper.map)
  }

  // MARK: - Hero

  private func recentEpisodes() async throws -> [HomeHeroItem] {
    let response = try await client.performRequest(
      with: WatchingSerialsRequest(subscribed: 1, type: nil),
      decodingType: ArrayData<WatchingSerial>.self,
      forceRefresh: false)
    let cutoff = Date().timeIntervalSince1970 - Self.recentWindow
    return response.items
      .filter { Self.supportedTypes.contains($0.type) && ($0.new ?? 0) > 0 }
      .compactMap { serial -> HomeHeroItem? in
        guard let contentID = ContentID(provider: .kinoPub, integerValue: serial.id) else { return nil }
        return HomeHeroItem(
          contentID: contentID,
          kind: MediaKind(rawType: serial.type),
          localizedTitle: serial.localizedTitle,
          posterURL: URL(string: serial.posters.wide ?? serial.posters.big ?? ""))
      }
      .prefix(2)
      .map { $0 }
  }

  private func buildHero(personalized: [HomeHeroItem], general: [MediaSummary]) async throws -> [HomeHeroItem] {
    var seen = Set<ContentID>()
    var hero: [HomeHeroItem] = []
    for item in personalized where seen.insert(item.contentID).inserted {
      hero.append(item)
    }
    for item in general where hero.count < 6 {
      guard seen.insert(item.id).inserted else { continue }
      hero.append(enrichedHeroItem(from: item))
    }
    // Catalog rows frequently omit the playable trailer URL. Enrich this small hero set from item
    // details so Home can show real muted previews without a large fan-out.
    var enriched: [HomeHeroItem] = []
    for item in hero {
      guard !Task.isCancelled else { return enriched }
      enriched.append(await enrichTrailer(item))
    }
    return enriched
  }

  private func enrichTrailer(_ item: HomeHeroItem) async -> HomeHeroItem {
    guard item.trailerURL == nil, let numericID = item.contentID.integerValue else { return item }
    guard let response = try? await client.performRequest(
      with: ItemDetailsRequest(id: String(numericID)),
      decodingType: SingleItemData<MediaItem>.self,
      forceRefresh: false),
      let mapped = KinoPubMediaMapper.mapDetails(response.item),
      let trailerURL = mapped.trailerURL
    else { return item }
    return HomeHeroItem(
      contentID: item.contentID,
      kind: mapped.kind,
      localizedTitle: item.localizedTitle,
      posterURL: mapped.artwork.wide ?? mapped.artwork.large ?? item.posterURL,
      trailerURL: trailerURL,
      genres: mapped.metadata.genres,
      plot: mapped.metadata.plot,
      imdbRating: mapped.metadata.imdbRating,
      kinopoiskRating: mapped.metadata.kinopoiskRating)
  }

  private func enrichedHeroItem(from summary: MediaSummary) -> HomeHeroItem {
    HomeHeroItem(
      contentID: summary.id,
      kind: summary.kind,
      localizedTitle: summary.localizedTitle,
      posterURL: URL(string: summary.posters.medium),
      genres: summary.genres.map(\.title),
      imdbRating: summary.imdbRating,
      kinopoiskRating: summary.kinopoiskRating)
  }

  private static let recentWindow: TimeInterval = 14 * 24 * 60 * 60
  private static let supportedTypes: Set<String> = ["serial", "docuserial", "tvshow"]

  public enum HomeFeedError: Error {
    case empty
  }
}
