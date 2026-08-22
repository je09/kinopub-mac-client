import Foundation
import Anime365Backend
import KinoPubDomain

/// Anime365 recommendations: "related" comes from the anime365 catalog (same series list), and
/// there is no person search, so the people shelves stay empty.
public struct Anime365RecommendationAdapter: RecommendationRepository {
  private let catalog: Anime365CatalogAdapter

  public init(catalog: Anime365CatalogAdapter) {
    self.catalog = catalog
  }

  public func related(to item: MediaSummary) async throws -> [MediaSummary] {
    let page = try await catalog.mediaSummaries(query: MediaQuery(), forceRefresh: false)
    return page.items.filter { $0.id != item.id }.prefix(15).map { $0 }
  }

  public func moreLike(
    item: MediaSummary,
    director: String?,
    actor: String?
  ) async throws -> (director: [MediaSummary], actor: [MediaSummary]) {
    ([], [])
  }
}
