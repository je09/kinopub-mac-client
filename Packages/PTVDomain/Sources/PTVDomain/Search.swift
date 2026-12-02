import Foundation

// MARK: - Genre

public struct Genre: Equatable, Hashable, Identifiable, Sendable, Codable {
  public let id: Int
  public let title: String

  public init?(id: Int, title: String) {
    let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard id > 0, !normalizedTitle.isEmpty else { return nil }
    self.id = id
    self.title = normalizedTitle
  }
}

/// Provider-neutral country option for catalog filters (kino.pub sends the numeric country id).
public struct Country: Equatable, Hashable, Identifiable, Sendable {
  public let id: Int
  public let title: String

  public init?(id: Int, title: String) {
    let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard id > 0, !normalizedTitle.isEmpty else { return nil }
    self.id = id
    self.title = normalizedTitle
  }
}

// MARK: - MediaKind

/// The content type of a media item, normalized from the transport's raw `type` string.
/// Unknown types map to `.unknown` so a single unrecognized value never breaks a list.
public enum MediaKind: Equatable, Hashable, Sendable, Codable {
  case movie
  case serial
  case threeD
  case concert
  case documovie
  case docuserial
  case tvshow
  /// Anime series (Anime365's primary type).
  case anime
  case unknown

  public init(rawType: String) {
    switch rawType {
    case "movie": self = .movie
    case "serial": self = .serial
    case "3D": self = .threeD
    case "concert": self = .concert
    case "documovie": self = .documovie
    case "docuserial": self = .docuserial
    case "tvshow": self = .tvshow
    case "anime": self = .anime
    default: self = .unknown
    }
  }

  public var isSeries: Bool {
    switch self {
    case .serial, .docuserial, .tvshow, .anime: return true
    default: return false
    }
  }

  /// Transport `type` string for this kind (reverse of `init(rawType:)`).
  public var rawTypeValue: String {
    switch self {
    case .movie: return "movie"
    case .serial: return "serial"
    case .threeD: return "3D"
    case .concert: return "concert"
    case .documovie: return "documovie"
    case .docuserial: return "docuserial"
    case .tvshow: return "tvshow"
    case .anime: return "anime"
    case .unknown: return "movie"
    }
  }

  /// The provider wire value that produced this kind (stable for filters).
  public var rawValue: String {
    switch self {
    case .movie: return "movie"
    case .serial: return "serial"
    case .threeD: return "3D"
    case .concert: return "concert"
    case .documovie: return "documovie"
    case .docuserial: return "docuserial"
    case .tvshow: return "tvshow"
    case .anime: return "anime"
    case .unknown: return "unknown"
    }
  }

  /// Display title mirroring the transport's `MediaType` labels; empty for unknown kinds so
  /// callers can omit the type from metadata lines.
  public var title: String {
    switch self {
    case .movie: return "Movie"
    case .serial: return "Serial"
    case .threeD: return "3D"
    case .concert: return "Concert"
    case .documovie: return "Documental"
    case .docuserial: return "Documental Series"
    case .tvshow: return "TV Show"
    case .anime: return "Anime"
    case .unknown: return ""
    }
  }
}

// MARK: - PosterSet

public struct PosterSet: Equatable, Hashable, Sendable, Codable {
  public let small: String
  public let medium: String
  public let wide: String?

  public init(small: String, medium: String, wide: String? = nil) {
    self.small = small
    self.medium = medium
    self.wide = wide
  }
}

// MARK: - MediaSummary

/// A validated summary of a media title for list/catalog surfaces. Carries the fields the search
/// presentation needs (title, kind, posters, credits) without the full transport payload.
/// A franchise grouping key: the title with trailing season markers stripped
/// ("... 3 сезон", "Mushoku Tensei III", "Season 2", "Part 2") so seasons collapse into one result.
public enum FranchiseKey {
  public static func make(from title: String) -> String {
    var base = TitleIdentity.normalize(title: title)
    // "... 3 сезон" / "... сезон 3"
    base = base.replacingOccurrences(
      of: #"(?:сезон\s*(\d+)|(\d+)\s*сезон(?:а|ов)?)"#,
      with: "",
      options: .regularExpression)
    // "mushoku tensei iii" (roman numeral) — also mid-title before a ": subtitle"
    base = base.replacingOccurrences(
      of: #"\s(?:iv|ix|v?i{1,3}|x)(?=[:\s]|$)"#,
      with: "",
      options: .regularExpression)
    base = base.replacingOccurrences(
      of: #"\s(?:season|part)\s*(\d+)(?=[:\s]|$)"#,
      with: "",
      options: .regularExpression)
    // "... Часть 2" (Cyrillic) and a bare trailing season digit ("... мире 2. Часть 2") — the
    // RU titles of parts carry the season marker without the word "сезон".
    base = base.replacingOccurrences(
      of: #"(?:\.\s*)?часть\s*(\d+)"#,
      with: "",
      options: .regularExpression)
    base = base.replacingOccurrences(
      of: #"\s\d+\.?\s*$"#,
      with: "",
      options: .regularExpression)
    return base.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

public struct MediaSummary: Equatable, Hashable, Identifiable, Sendable, Codable {
  public let id: ContentID
  public let title: String
  public let year: Int
  public let type: String
  public let cast: String
  public let director: String
  public let genres: [Genre]
  public let posters: PosterSet
  public let kinopoiskRating: Double?
  public let imdbRating: Double?
  /// MyAnimeList score (0–10); anime providers carry it (the API reports it as a string).
  public let malRating: Double?
  public let isSkeleton: Bool

  public init?(
    id: ContentID,
    title: String,
    year: Int,
    type: String,
    cast: String,
    director: String,
    genres: [Genre],
    posters: PosterSet,
    kinopoiskRating: Double? = nil,
    imdbRating: Double? = nil,
    malRating: Double? = nil,
    isSkeleton: Bool = false
  ) {
    let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalizedTitle.isEmpty else { return nil }
    self.id = id
    self.title = normalizedTitle
    self.year = year
    self.type = type
    self.cast = cast
    self.director = director
    self.genres = genres
    self.posters = posters
    self.kinopoiskRating = kinopoiskRating
    self.imdbRating = imdbRating
    self.malRating = malRating
    self.isSkeleton = isSkeleton
  }

  public var kind: MediaKind { MediaKind(rawType: type) }
  public var isSeries: Bool { kind.isSeries }

  /// First title segment ("Russian / Original" style titles) for display.
  public var localizedTitle: String {
    title.split(separator: "/").first?.trimmingCharacters(in: .whitespaces) ?? title
  }

  /// Last title segment; used where the original title matters.
  public var originalTitle: String {
    title.split(separator: "/").last?.trimmingCharacters(in: .whitespaces) ?? title
  }

  /// The transport's own label for the kind; empty when unrecognized (mirrors `kind.title`).
  public var typeTitle: String { kind.title }

  public var primaryGenreTitle: String? {
    genres.first?.title
  }
}

// MARK: - PersonSearchResult

/// A person surfaced from a search (actor/director). kino.pub returns films rather than person
/// entities, so a person is recovered from the matched films' credits and can hold both roles
/// (e.g. Jackie Chan is both an actor and a director).
public struct PersonSearchResult: Equatable, Hashable, Identifiable, Sendable {
  public let name: String
  public let isActor: Bool
  public let isDirector: Bool

  public init?(name: String, isActor: Bool, isDirector: Bool) {
    let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalizedName.isEmpty else { return nil }
    self.name = normalizedName
    self.isActor = isActor
    self.isDirector = isDirector
  }

  public var id: String { name }
  public var displayName: String { name }

  /// Field used to open their filmography (acting is usually the larger set).
  public var field: SearchField { isActor ? .cast : .director }
}

// MARK: - SearchField

/// The search field a query targets. `.title` matches by title; person fields use the reliable
/// cast=/director= filter (the transport's full-text `search?field=` misses most people).
public enum SearchField: String, Equatable, Hashable, Sendable {
  case title
  case cast
  case director

  public var isPerson: Bool { self != .title }
}

// MARK: - CatalogQuery

/// A catalog browse query (genre grid, representative posters). Hides the transport's filter
/// envelope and the facets the server silently ignores.
public struct CatalogQuery: Equatable, Hashable, Sendable {
  public enum ContentKind: Equatable, Hashable, Sendable {
    case all
    case movie
    case serial
  }

  public enum Sort: String, Equatable, Hashable, Sendable {
    case ratingDescending = "rating-"
  }

  public var kind: ContentKind
  public var genreID: Int?
  public var sort: Sort?
  /// Filter by director / cast name (people shelves).
  public var director: String?
  public var cast: String?

  public init(kind: ContentKind = .all, genreID: Int? = nil, sort: Sort? = nil,
              director: String? = nil, cast: String? = nil) {
    self.kind = kind
    self.genreID = genreID
    self.sort = sort
    self.director = director
    self.cast = cast
  }
}

// MARK: - Page

/// A validated page of domain items with its pagination metadata; the transport's paginated
/// response envelope never reaches the UI layer.
public struct Page<Element: Hashable & Sendable>: Equatable, Hashable, Sendable {
  public let items: [Element]
  public let total: Int
  public let current: Int
  public let perPage: Int

  public init(items: [Element], total: Int, current: Int, perPage: Int) {
    self.items = items
    self.total = total
    self.current = current
    self.perPage = perPage
  }

  public var hasMore: Bool { current < total }
  public var nextPage: Int { current + 1 }
}

// MARK: - SearchRepository

/// The search/catalog read surface used by the search feature. Hides request names, response
/// envelopes, the person-field endpoint fallback, and pagination DTOs.
public protocol SearchRepository: Sendable {
  func search(query: String, field: SearchField, page: Int?) async throws -> Page<MediaSummary>
  func filter(_ query: CatalogQuery, page: Int?) async throws -> Page<MediaSummary>
  func genres() async throws -> [Genre]
}

// MARK: - Recommendations

/// Provider-neutral recommendation contract. Each provider decides its own related/people semantics
/// (kino.pub uses genre + director/cast filters; Anime365 uses its own catalog and has no person
/// search). Presentation never builds provider-specific filter queries for these shelves.
public protocol RecommendationRepository: Sendable {
  /// Titles similar to the given one (the provider decides how to match).
  func related(to item: MediaSummary) async throws -> [MediaSummary]
  /// More by the same director / with the same actor (may be empty when the provider has no
  /// person search).
  func moreLike(
    item: MediaSummary,
    director: String?,
    actor: String?
  ) async throws -> (director: [MediaSummary], actor: [MediaSummary])
}
