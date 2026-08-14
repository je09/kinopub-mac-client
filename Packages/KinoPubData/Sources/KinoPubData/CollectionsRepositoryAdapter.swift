import Foundation
import KinoPubBackend
import KinoPubDomain

public struct CollectionsRepositoryAdapter: CollectionsRepository {
  private let client: any HTTPClient

  public init(client: any HTTPClient) {
    self.client = client
  }

  public func collections(page: Int?, sort: CollectionSort) async throws -> Page<CuratedCollection> {
    let response = try await client.performRequest(
      with: CollectionsRequest(page: page, sort: sort.transportValue),
      decodingType: CollectionsData.self
    )
    return PageMapper.map(
      response.collections.compactMap(CollectionMapper.map),
      pagination: response.pagination,
      requestedPage: page
    )
  }

  public func collection(id: Int, page: Int?) async throws -> CollectionContents {
    let response = try await client.performRequest(
      with: CollectionViewRequest(id: id, page: page),
      decodingType: CollectionItemsData.self
    )
    return CollectionContents(
      collection: response.collection.flatMap(CollectionMapper.map),
      items: PageMapper.map(
        response.items.compactMap(MediaSummaryMapper.map),
        pagination: response.pagination,
        requestedPage: page
      )
    )
  }
}

private enum CollectionMapper {
  static func map(_ dto: Collection) -> CuratedCollection? {
    CuratedCollection(
      id: dto.id,
      title: dto.title,
      watchersCount: dto.watchers,
      viewsCount: dto.views,
      itemsCount: dto.itemsCount,
      createdAt: dto.created.map { Date(timeIntervalSince1970: TimeInterval($0)) },
      updatedAt: dto.updated.map { Date(timeIntervalSince1970: TimeInterval($0)) }
    )
  }
}

private enum PageMapper {
  static func map<Element: Hashable & Sendable>(
    _ items: [Element],
    pagination: Pagination?,
    requestedPage: Int?
  ) -> Page<Element> {
    Page(
      items: items,
      total: pagination?.total ?? 1,
      current: pagination?.current ?? requestedPage ?? 1,
      perPage: pagination?.perpage ?? items.count
    )
  }
}

private extension CollectionSort {
  var transportValue: String {
    switch self {
    case .newest: return "created-"
    case .popular: return "watchers-"
    case .mostViewed: return "views-"
    }
  }
}
