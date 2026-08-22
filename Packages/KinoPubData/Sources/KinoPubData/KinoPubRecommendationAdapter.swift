import Foundation
import KinoPubBackend
import KinoPubDomain

/// kino.pub recommendations: related via the same primary genre + content type; people shelves via
/// the `director=`/`cast=` filter fields (the transport's person search).
public struct KinoPubRecommendationAdapter: RecommendationRepository {
  private let search: any SearchRepository

  public init(search: any SearchRepository) {
    self.search = search
  }

  public func related(to item: MediaSummary) async throws -> [MediaSummary] {
    let query = CatalogQuery(
      kind: item.isSeries ? .serial : .movie,
      genreID: item.genres.first?.id)
    let page = try await search.filter(query, page: nil)
    return page.items.filter { $0.id != item.id }.prefix(15).map { $0 }
  }

  public func moreLike(
    item: MediaSummary,
    director: String?,
    actor: String?
  ) async throws -> (director: [MediaSummary], actor: [MediaSummary]) {
    let kind: CatalogQuery.ContentKind = item.isSeries ? .serial : .movie
    let directorItems = try await Self.filtered(
      search: search, kind: kind, director: director, actor: nil, exclude: item.id)
    let actorItems = try await Self.filtered(
      search: search, kind: kind, director: nil, actor: actor, exclude: item.id)
    return (directorItems, actorItems)
  }

  private static func filtered(
    search: any SearchRepository,
    kind: CatalogQuery.ContentKind,
    director: String?,
    actor: String?,
    exclude: ContentID
  ) async throws -> [MediaSummary] {
    guard director != nil || actor != nil else { return [] }
    let page = try await search.filter(
      CatalogQuery(kind: kind, sort: .ratingDescending, director: director, cast: actor),
      page: nil)
    return page.items.filter { $0.id != exclude }.prefix(15).map { $0 }
  }
}
