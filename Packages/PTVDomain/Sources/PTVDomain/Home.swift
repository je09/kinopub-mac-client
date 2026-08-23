import Foundation

/// A provider-neutral Home shelf: a ranked/unranked row of media summaries.
public struct HomeShelf: Equatable, Sendable, Identifiable, Codable {
  public enum Category: String, Sendable, Codable {
    case movie
    case serial
  }

  public let id: UUID
  public let title: String
  public let items: [MediaSummary]
  public let ranked: Bool
  /// Content category this shelf maps to (sidebar visibility / catalog deep link).
  public let category: Category?

  public init(id: UUID = UUID(), title: String, items: [MediaSummary], ranked: Bool, category: Category? = nil) {
    self.id = id
    self.title = title
    self.items = items
    self.ranked = ranked
    self.category = category
  }
}

/// A provider-neutral Home hero carousel item (playable preview with trailer).
public struct HomeHeroItem: Equatable, Sendable, Identifiable, Codable {
  public let contentID: ContentID
  public let kind: MediaKind
  public let localizedTitle: String
  public let posterURL: URL?
  public let trailerURL: URL?
  public let genres: [String]
  public let plot: String?
  public let imdbRating: Double?
  public let kinopoiskRating: Double?

  public var id: ContentID { contentID }

  public init(
    contentID: ContentID,
    kind: MediaKind = MediaKind(rawType: "movie"),
    localizedTitle: String,
    posterURL: URL? = nil,
    trailerURL: URL? = nil,
    genres: [String] = [],
    plot: String? = nil,
    imdbRating: Double? = nil,
    kinopoiskRating: Double? = nil
  ) {
    self.contentID = contentID
    self.kind = kind
    self.localizedTitle = localizedTitle
    self.posterURL = posterURL
    self.trailerURL = trailerURL
    self.genres = genres
    self.plot = plot
    self.imdbRating = imdbRating
    self.kinopoiskRating = kinopoiskRating
  }
}

public struct HomeFeed: Equatable, Sendable, Codable {
  public let shelves: [HomeShelf]
  public let hero: [HomeHeroItem]

  public init(shelves: [HomeShelf], hero: [HomeHeroItem]) {
    self.shelves = shelves
    self.hero = hero
  }
}

/// Provider-neutral Home feed capability. Fresh-content shelves, the popular feed and the hero
/// set (with trailer enrichment) are resolved by the adapter.
public protocol HomeFeedRepository: Sendable {
  func home(forceRefresh: Bool) async throws -> HomeFeed
}
