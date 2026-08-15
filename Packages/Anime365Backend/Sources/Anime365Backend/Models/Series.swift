import Foundation

/// A series (anime title) as returned by `/series`.
public struct Series: Codable, Identifiable, Hashable, Sendable {
  public let id: Int
  public let myAnimeListId: Int?
  public let myAnimeListScore: Double?
  public let worldArtScore: Double?
  public let numberOfEpisodes: Int?
  public let season: String?
  public let year: Int?
  public let type: String?
  public let typeTitle: String?
  public let isActive: Int?
  public let isAiring: Int?
  public let isHentai: Int?
  public let posterUrl: String?
  public let posterUrlSmall: String?
  /// Titles keyed by language code (e.g. "ru", "en", "original").
  public let titles: [String: String]?
  public let links: [String: String]?

  private enum CodingKeys: String, CodingKey {
    case id
    case myAnimeListId = "myAnimeListId"
    case myAnimeListScore = "myAnimeListScore"
    case worldArtScore = "worldArtScore"
    case numberOfEpisodes = "numberOfEpisodes"
    case season, year, type, typeTitle
    case isActive = "isActive"
    case isAiring = "isAiring"
    case isHentai = "isHentai"
    case posterUrl = "posterUrl"
    case posterUrlSmall = "posterUrlSmall"
    case titles, links
  }

  public init(
    id: Int,
    myAnimeListId: Int? = nil,
    myAnimeListScore: Double? = nil,
    worldArtScore: Double? = nil,
    numberOfEpisodes: Int? = nil,
    season: String? = nil,
    year: Int? = nil,
    type: String? = nil,
    typeTitle: String? = nil,
    isActive: Int? = nil,
    isAiring: Int? = nil,
    isHentai: Int? = nil,
    posterUrl: String? = nil,
    posterUrlSmall: String? = nil,
    titles: [String: String]? = nil,
    links: [String: String]? = nil
  ) {
    self.id = id
    self.myAnimeListId = myAnimeListId
    self.myAnimeListScore = myAnimeListScore
    self.worldArtScore = worldArtScore
    self.numberOfEpisodes = numberOfEpisodes
    self.season = season
    self.year = year
    self.type = type
    self.typeTitle = typeTitle
    self.isActive = isActive
    self.isAiring = isAiring
    self.isHentai = isHentai
    self.posterUrl = posterUrl
    self.posterUrlSmall = posterUrlSmall
    self.titles = titles
    self.links = links
  }
}
