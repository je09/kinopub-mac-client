import Foundation

public enum CollectionSort: Equatable, Hashable, Sendable {
  case newest
  case popular
  case mostViewed
}

public struct CuratedCollection: Equatable, Hashable, Identifiable, Sendable {
  public let id: Int
  public let title: String
  public let watchersCount: Int?
  public let viewsCount: Int?
  public let itemsCount: Int?
  public let createdAt: Date?
  public let updatedAt: Date?

  public init?(
    id: Int,
    title: String,
    watchersCount: Int? = nil,
    viewsCount: Int? = nil,
    itemsCount: Int? = nil,
    createdAt: Date? = nil,
    updatedAt: Date? = nil
  ) {
    let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard id > 0, !normalizedTitle.isEmpty else { return nil }
    self.id = id
    self.title = normalizedTitle
    self.watchersCount = watchersCount
    self.viewsCount = viewsCount
    self.itemsCount = itemsCount
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }
}

public struct CollectionContents: Equatable, Hashable, Sendable {
  public let collection: CuratedCollection?
  public let items: Page<MediaSummary>

  public init(collection: CuratedCollection?, items: Page<MediaSummary>) {
    self.collection = collection
    self.items = items
  }
}

public protocol CollectionsRepository: Sendable {
  func collections(page: Int?, sort: CollectionSort) async throws -> Page<CuratedCollection>
  func collection(id: Int, page: Int?) async throws -> CollectionContents
}
