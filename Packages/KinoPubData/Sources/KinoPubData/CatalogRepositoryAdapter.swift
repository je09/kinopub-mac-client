import Foundation
import KinoPubBackend
import KinoPubDomain

/// kino.pub implementation of the provider-neutral catalog browse contract. Maps `MediaQuery` onto
/// the `/v1/items` filter/search endpoints, applies the client-side-only facets (rating/HD/4K/AC3)
/// that the mobile API silently ignores, and maps results into domain summaries.
public struct CatalogRepositoryAdapter: CatalogRepository {
  private let client: any HTTPClient
  /// kino.pub default page size (matches the catalog's pagination anchor).
  private static let pageSize = 50

  public init(client: any HTTPClient) {
    self.client = client
  }

  public func mediaSummaries(query: MediaQuery, forceRefresh: Bool) async throws -> CatalogPage<MediaSummary> {
    let page = query.offset > 0 ? (query.offset / Self.pageSize) + 1 : nil
    let request: any Endpoint
    if let text = query.query, !text.isEmpty {
      request = SearchItemsRequest(
        contentType: query.kind.flatMap(\.mediaType),
        page: page,
        query: text,
        field: nil)
    } else {
      request = FilterItemsRequest(
        contentType: query.kind.flatMap(\.mediaType),
        genres: query.genre.flatMap(Int.init).map { [$0] },
        countries: query.country.flatMap(Int.init).map { [$0] },
        year: query.year,
        sort: query.sort,
        imdb: query.imdbMin.map { String(format: "%g", $0) },
        kinopoisk: query.kinopoiskMin.map { String(format: "%g", $0) },
        quality: Self.qualityParams(query),
        conditions: Self.conditionParams(query),
        period: query.period,
        page: page)
    }
    let response = try await client.performRequest(
      with: request,
      decodingType: PaginatedData<MediaItem>.self,
      forceRefresh: forceRefresh)
    let items = Self.applyClientSideFacets(response.items, query: query)
    return CatalogPage(
      items: items.compactMap(MediaSummaryMapper.map),
      offset: query.offset,
      total: response.pagination.total,
      hasMore: response.pagination.current < response.pagination.total)
  }

  public func mediaDetails(contentID: ContentID) async throws -> MediaDetails {
    guard contentID.provider == .kinoPub, let numericID = contentID.integerValue else {
      throw MediaError.invalidContent(contentID)
    }
    do {
      let response = try await client.performRequest(
        with: ItemDetailsRequest(id: String(numericID)),
        decodingType: SingleItemData<MediaItem>.self,
        forceRefresh: false)
      guard let details = KinoPubMediaMapper.mapDetails(response.item) else {
        throw MediaError.invalidContent(contentID)
      }
      return details
    } catch let error as MediaError {
      throw error
    } catch is CancellationError {
      throw MediaError.transport(.cancelled)
    } catch {
      throw MediaError.transport(.unknown)
    }
  }

  // MARK: - Client-side facets

  private static func applyClientSideFacets(_ items: [MediaItem], query: MediaQuery) -> [MediaItem] {
    guard hasClientSideFacets(query) else { return items }
    return items.filter { clientSideMatches($0, query: query) }
  }

  private static func hasClientSideFacets(_ query: MediaQuery) -> Bool {
    (query.imdbMin ?? 0) > 0
      || (query.kinopoiskMin ?? 0) > 0
      || query.qualityMin != nil
      || query.qualityMax != nil
      || query.requiresAC3 == true
  }

  /// The mobile `/v1/items` API only honors type/genre/country/year/sort; the rating/HD/4K/AC3
  /// facets the web applies server-side are silently ignored, so apply them on the fetched results.
  private static func clientSideMatches(_ item: MediaItem, query: MediaQuery) -> Bool {
    if let imdbMin = query.imdbMin, imdbMin > 0, (item.imdbRating ?? 0) < imdbMin { return false }
    if let kinopoiskMin = query.kinopoiskMin, kinopoiskMin > 0, (item.kinopoiskRating ?? 0) < kinopoiskMin {
      return false
    }
    if query.requiresAC3 == true, (item.ac3 ?? 0) != 1 { return false }
    if let qualityMin = query.qualityMin, item.quality < qualityMin { return false }
    if let qualityMax = query.qualityMax, item.quality >= qualityMax { return false }
    return true
  }

  /// HD / 4K quality identifiers (best-effort, mirrors the app's web-filter mapping).
  private static func qualityParams(_ query: MediaQuery) -> [String]? {
    var values: [String] = []
    if let min = query.qualityMin {
      if min >= 2160 { values.append("4k") }
      if min >= 720 && min < 2160 { values.append("hd") }
    }
    return values.isEmpty ? nil : values
  }

  /// HD-exclusion / AC3 conditions (best-effort).
  private static func conditionParams(_ query: MediaQuery) -> [String]? {
    var values: [String] = []
    if let max = query.qualityMax, max <= 720 { values.append("without_hd") }
    if query.requiresAC3 == true { values.append("ac3") }
    return values.isEmpty ? nil : values
  }
}

private extension MediaKind {
  var mediaType: MediaType? {
    switch self {
    case .movie: return .movie
    case .serial: return .serial
    case .threeD: return .threeD
    case .concert: return .concert
    case .documovie: return .documovie
    case .docuserial: return .docuserial
    case .tvshow: return .tvshow
    case .anime: return .serial
    case .unknown: return nil
    }
  }
}
