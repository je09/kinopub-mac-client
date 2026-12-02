import Foundation

/// A description block (`{"source": ..., "value": ...}`) in a series' `descriptions` array.
public struct SeriesDescription: Codable, Hashable, Sendable {
  public let source: String?
  public let value: String?

  public init(source: String? = nil, value: String? = nil) {
    self.source = source
    self.value = value
  }
}

/// A genre (`{"id","title","url"}`) in a series' `genres` array.
public struct SeriesGenre: Codable, Hashable, Sendable {
  public let id: Int?
  public let title: String?
  public let url: String?

  public init(id: Int? = nil, title: String? = nil, url: String? = nil) {
    self.id = id
    self.title = title
    self.url = url
  }
}

/// A link (title + url) in a series' `links` array.
public struct SeriesLink: Codable, Hashable, Sendable {
  public let title: String?
  public let url: String?

  public init(title: String? = nil, url: String? = nil) {
    self.title = title
    self.url = url
  }
}

/// A series (anime title) as returned by `/series`.
///
/// Verified against the live API (smotret-anime.com): `links` is an array of `{title,url}` objects
/// and the scores are strings (e.g. "8.93"), so the DTO decodes them tolerantly.
public struct Series: Codable, Identifiable, Hashable, Sendable {
  public let id: Int
  public let imdbId: Int?
  public let myAnimeListId: Int?
  public let anilistId: Int?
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
  /// External references (MyAnimeList, AniList, Shikimori, Wikipedia, ...).
  public let links: [SeriesLink]?
  /// Plot/description blocks by source (e.g. shikimori.me).
  public let descriptions: [SeriesDescription]?
  /// Genres (Экшен, Комедия, ...).
  public let genres: [SeriesGenre]?

  private enum CodingKeys: String, CodingKey {
    case id
    case imdbId = "imdbId"
    case myAnimeListId = "myAnimeListId"
    case anilistId = "anilistId"
    case myAnimeListScore = "myAnimeListScore"
    case worldArtScore = "worldArtScore"
    case numberOfEpisodes = "numberOfEpisodes"
    case season, year, type, typeTitle
    case isActive = "isActive"
    case isAiring = "isAiring"
    case isHentai = "isHentai"
    case posterUrl = "posterUrl"
    case posterUrlSmall = "posterUrlSmall"
    case titles, links, descriptions, genres
  }

  public init(
    id: Int,
    imdbId: Int? = nil,
    myAnimeListId: Int? = nil,
    anilistId: Int? = nil,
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
    links: [SeriesLink]? = nil,
    descriptions: [SeriesDescription]? = nil,
    genres: [SeriesGenre]? = nil
  ) {
    self.id = id
    self.imdbId = imdbId
    self.myAnimeListId = myAnimeListId
    self.anilistId = anilistId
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
    self.descriptions = descriptions
    self.genres = genres
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(Int.self, forKey: .id)
    imdbId = try container.decodeIfPresent(Int.self, forKey: .imdbId)
    myAnimeListId = try container.decodeIfPresent(Int.self, forKey: .myAnimeListId)
    anilistId = try container.decodeIfPresent(Int.self, forKey: .anilistId)
    // Scores arrive as strings on the live API (e.g. "8.93"), tolerate numbers too.
    myAnimeListScore = try container.decodeIfPresent(TolerantDouble.self, forKey: .myAnimeListScore)?.value
    worldArtScore = try container.decodeIfPresent(TolerantDouble.self, forKey: .worldArtScore)?.value
    numberOfEpisodes = try container.decodeIfPresent(Int.self, forKey: .numberOfEpisodes)
    season = try container.decodeIfPresent(String.self, forKey: .season)
    year = try container.decodeIfPresent(Int.self, forKey: .year)
    type = try container.decodeIfPresent(String.self, forKey: .type)
    typeTitle = try container.decodeIfPresent(String.self, forKey: .typeTitle)
    isActive = try container.decodeIfPresent(Int.self, forKey: .isActive)
    isAiring = try container.decodeIfPresent(Int.self, forKey: .isAiring)
    isHentai = try container.decodeIfPresent(Int.self, forKey: .isHentai)
    posterUrl = try container.decodeIfPresent(String.self, forKey: .posterUrl)
    posterUrlSmall = try container.decodeIfPresent(String.self, forKey: .posterUrlSmall)
    titles = try container.decodeIfPresent([String: String].self, forKey: .titles)
    links = try container.decodeIfPresent([SeriesLink].self, forKey: .links)
    descriptions = try container.decodeIfPresent([SeriesDescription].self, forKey: .descriptions)
    genres = try container.decodeIfPresent([SeriesGenre].self, forKey: .genres)
  }
}
