import Foundation

/// Provider-neutral pagination envelope. `offset` is the starting index of `items`; `hasMore`
/// tells the caller whether a subsequent page exists.
public struct CatalogPage<Item: Equatable & Sendable>: Equatable, Sendable {
  public let items: [Item]
  public let offset: Int
  public let total: Int?
  public let hasMore: Bool

  public init(items: [Item], offset: Int, total: Int?, hasMore: Bool) {
    self.items = items
    self.offset = offset
    self.total = total
    self.hasMore = hasMore
  }
}

/// Provider-neutral catalog filter. Only fields the provider advertises are used; unknown filter
/// values are preserved and validated by the mapping layer. Hashable so it can ride navigation
/// route payloads.
public struct MediaQuery: Equatable, Hashable, Sendable {
  public let query: String?
  public let kind: MediaKind?
  /// Provider-scoped genre identifier (kino.pub sends the numeric genre id).
  public let genre: String?
  /// Provider-scoped country identifier (kino.pub sends the numeric country id).
  public let country: String?
  public let year: String?
  /// Provider-scoped recency period (e.g. "today"/"week"/"month" on kino.pub).
  public let period: String?
  public let sort: String?
  /// Minimum IMDb rating (0...10), applied by providers that cannot filter server-side.
  public let imdbMin: Double?
  /// Minimum Kinopoisk rating (0...10), applied by providers that cannot filter server-side.
  public let kinopoiskMin: Double?
  /// Minimum video resolution (e.g. 720 for HD-only, 2160 for 4K-only).
  public let qualityMin: Int?
  /// Maximum video resolution (exclusive; e.g. 720 excludes HD+).
  public let qualityMax: Int?
  /// Require the AC3 audio codec.
  public let requiresAC3: Bool?
  public let limit: Int?
  /// Zero-based index of the first item (page semantics are a transport concern).
  public let offset: Int

  public init(
    query: String? = nil,
    kind: MediaKind? = nil,
    genre: String? = nil,
    country: String? = nil,
    year: String? = nil,
    period: String? = nil,
    sort: String? = nil,
    imdbMin: Double? = nil,
    kinopoiskMin: Double? = nil,
    qualityMin: Int? = nil,
    qualityMax: Int? = nil,
    requiresAC3: Bool? = nil,
    limit: Int? = nil,
    offset: Int = 0
  ) {
    self.query = query
    self.kind = kind
    self.genre = genre
    self.country = country
    self.year = year
    self.period = period
    self.sort = sort
    self.imdbMin = imdbMin
    self.kinopoiskMin = kinopoiskMin
    self.qualityMin = qualityMin
    self.qualityMax = qualityMax
    self.requiresAC3 = requiresAC3
    self.limit = limit
    self.offset = offset
  }

  /// Returns a copy whose section kind is replaced (keeps every other facet, mirroring the
  /// catalog's movie/serial switch).
  public func replacingKind(with newKind: MediaKind?) -> MediaQuery {
    MediaQuery(
      query: query,
      kind: newKind,
      genre: genre,
      country: country,
      year: year,
      period: period,
      sort: sort,
      imdbMin: imdbMin,
      kinopoiskMin: kinopoiskMin,
      qualityMin: qualityMin,
      qualityMax: qualityMax,
      requiresAC3: requiresAC3,
      limit: limit,
      offset: offset)
  }
}

public protocol CatalogRepository: Sendable {
  func mediaSummaries(query: MediaQuery, forceRefresh: Bool) async throws -> CatalogPage<MediaSummary>
  func mediaDetails(contentID: ContentID) async throws -> MediaDetails
}

public protocol MediaDetailsRepository: Sendable {
  func details(for contentID: ContentID) async throws -> MediaDetails
}

public protocol EpisodeRepository: Sendable {
  func episodes(for contentID: ContentID) async throws -> [MediaSeason]
}

/// The playback role of a provider rendition: carries subtitles, a dubbed audio track, or the
/// original audio. Provider-neutral — adapters map their own type strings onto it.
public enum ProviderTranslationKind: String, Equatable, Sendable {
  case dubbing
  case subtitles
  case original
}

/// A provider translation selectable in the player (rendition/audio/subtitle track).
public struct ProviderTranslationOption: Equatable, Sendable, Identifiable {
  public let id: TranslationID
  /// Provider-neutral role (subtitles / dubbing / original audio).
  public let kind: ProviderTranslationKind
  /// ISO language code of the track ("ru", "en", "ja", ...).
  public let typeLang: String?
  /// Human-readable label ("Русские субтитры", "English dub", ...) provided by the adapter.
  public let displayTitle: String?

  public init(id: TranslationID, kind: ProviderTranslationKind, typeLang: String?, displayTitle: String?) {
    self.id = id
    self.kind = kind
    self.typeLang = typeLang
    self.displayTitle = displayTitle
  }
}

public protocol PlaybackRepository: Sendable {
  /// Resolve a concrete playback URL for an episode/translation combination.
  func playbackSource(
    for contentID: ContentID,
    episode: EpisodeID?,
    translation: TranslationID?
  ) async throws -> PlaybackSource

  /// Fetches an external subtitle asset (WebVTT) that requires the provider session; returns the
  /// raw file bytes. Default: nil result (no subtitles).
  func subtitleData(for url: URL) async throws -> Data?

  /// The provider's selectable translations for an item. Default: none (single-source providers).
  func availableTranslations(
    for contentID: ContentID,
    episode: EpisodeID?
  ) async throws -> [ProviderTranslationOption]

  /// Human-readable text for a refused stream. HTTP codes are provider-specific (kino.pub: 403
  /// is a rate limit; Anime365: 403 is a missing subscription), so each provider words its own
  /// failures. Default: the shared provider-neutral mapping.
  func failureMessage(nsError: NSError?, statusCode: Int?) -> String
}

public extension PlaybackRepository {
  func subtitleData(for url: URL) async throws -> Data? { nil }
  func availableTranslations(
    for contentID: ContentID,
    episode: EpisodeID?
  ) async throws -> [ProviderTranslationOption] { [] }
  func failureMessage(nsError: NSError?, statusCode: Int?) -> String {
    PlaybackFailureMessage.text(nsError: nsError, statusCode: statusCode)
  }
}
