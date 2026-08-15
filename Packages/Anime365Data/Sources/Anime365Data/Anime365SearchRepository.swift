import Foundation
import Anime365Backend
import KinoPubDomain

/// Search-shaped view over the Anime365 catalog. Person searches (cast/director) are unsupported:
/// the API has no person field, so those return an empty page.
public struct Anime365SearchRepository: SearchRepository {
  private let catalog: Anime365CatalogAdapter
  public var pageSize: Int { catalog.pageSize }

  public init(catalog: Anime365CatalogAdapter) {
    self.catalog = catalog
  }

  public func search(query: String, field: SearchField, page: Int?) async throws -> Page<MediaSummary> {
    guard field == .title else {
      return Page(items: [], total: 0, current: page ?? 1, perPage: pageSize)
    }
    let result = try await catalog.mediaSummaries(
      query: MediaQuery(query: query, offset: ((page ?? 1) - 1) * pageSize),
      forceRefresh: false)
    return Page(
      items: result.items,
      total: result.total ?? 0,
      current: page ?? 1,
      perPage: pageSize)
  }

  public func filter(_ query: CatalogQuery, page: Int?) async throws -> Page<MediaSummary> {
    let result = try await catalog.mediaSummaries(
      query: MediaQuery(
        kind: query.kind == .serial ? .anime : .anime,
        offset: ((page ?? 1) - 1) * pageSize),
      forceRefresh: false)
    return Page(
      items: result.items,
      total: result.total ?? 0,
      current: page ?? 1,
      perPage: pageSize)
  }

  public func genres() async throws -> [Genre] {
    // The Anime365 API surface used here has no genre catalog; the aggregator falls back to kino.pub.
    []
  }
}
