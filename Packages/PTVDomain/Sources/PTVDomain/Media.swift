import Foundation

// MARK: - Artwork

/// Stable, validated image URLs for a media title. All values are absolute https URLs or nil;
/// malformed wire URLs are rejected by the mapping layer, never by presentation.
/// A provider-scoped filter facet (genre/country) with the identifier the provider uses.
public struct MediaFacet: Equatable, Hashable, Sendable, Codable {
  public let id: Int
  public let title: String

  public init(id: Int, title: String) {
    self.id = id
    self.title = title
  }
}

public struct MediaArtwork: Equatable, Hashable, Sendable, Codable {
  public let small: URL?
  public let medium: URL?
  public let large: URL?
  public let wide: URL?

  public init(small: URL?, medium: URL?, large: URL?, wide: URL?) {
    self.small = small
    self.medium = medium
    self.large = large
    self.wide = wide
  }

  /// The best square-ish poster for a card.
  public var cardURL: URL? { medium ?? small ?? large }
}

// MARK: - Metadata
public struct MediaMetadata: Equatable, Hashable, Sendable, Codable {
  public let year: Int?
  public let plot: String?
  public let cast: String?
  public let director: String?
  public let genres: [String]
  public let countries: [String]
  /// Provider-scoped facet identifiers for deep-linking into filtered catalogs.
  public let genreFacets: [MediaFacet]
  public let countryFacets: [MediaFacet]
  public let durationSeconds: TimeInterval?
  /// Average episode/movie runtime in seconds (kino.pub reports average + total).
  public let averageDurationSeconds: TimeInterval?
  public let imdbVotes: Int?
  public let kinopoiskVotes: Int?
  /// Whether the series has concluded (drives the "Ongoing/Finished" status).
  public let finished: Bool?
  /// Provider rating on its native scale (kino.pub: 0–10 derived from percentage).
  public let rating: Double?
  public let ratingVotes: Int?
  /// Separate external scores kept for display parity (IMDb / Kinopoisk / kino.pub).
  public let imdbRating: Double?
  public let kinopoiskRating: Double?
  public let kinopubRating: Double?
  /// MyAnimeList score (anime titles; the live Anime365 API reports it as a string).
  public let malRating: Double?
  /// Best advertised vertical resolution (e.g. 2160, 1080); 0 when unknown.
  public let quality: Int
  public let hasAC3: Bool
  /// Audio/translation label (e.g. "Русский. Дубляж…").
  public let voice: String?
  public let externalIDs: ExternalMediaIDs

  public init(
    year: Int? = nil,
    plot: String? = nil,
    cast: String? = nil,
    director: String? = nil,
    genres: [String] = [],
    countries: [String] = [],
    genreFacets: [MediaFacet] = [],
    countryFacets: [MediaFacet] = [],
    durationSeconds: TimeInterval? = nil,
    averageDurationSeconds: TimeInterval? = nil,
    imdbVotes: Int? = nil,
    kinopoiskVotes: Int? = nil,
    finished: Bool? = nil,
    rating: Double? = nil,
    ratingVotes: Int? = nil,
    imdbRating: Double? = nil,
    kinopoiskRating: Double? = nil,
    kinopubRating: Double? = nil,
    malRating: Double? = nil,
    quality: Int = 0,
    hasAC3: Bool = false,
    voice: String? = nil,
    externalIDs: ExternalMediaIDs = ExternalMediaIDs()
  ) {
    self.year = year
    self.plot = plot
    self.cast = cast
    self.director = director
    self.genres = genres
    self.countries = countries
    self.genreFacets = genreFacets
    self.countryFacets = countryFacets
    self.durationSeconds = durationSeconds
    self.averageDurationSeconds = averageDurationSeconds
    self.imdbVotes = imdbVotes
    self.kinopoiskVotes = kinopoiskVotes
    self.finished = finished
    self.rating = rating
    self.ratingVotes = ratingVotes
    self.imdbRating = imdbRating
    self.kinopoiskRating = kinopoiskRating
    self.kinopubRating = kinopubRating
    self.malRating = malRating
    self.quality = quality
    self.hasAC3 = hasAC3
    self.voice = voice
    self.externalIDs = externalIDs
  }
}

/// References into third-party catalogs. Values are opaque; they are never used as local identities.
public struct ExternalMediaIDs: Equatable, Hashable, Sendable, Codable {
  public let imdb: String?
  public let kinopoisk: Int?
  public let mal: Int?
  public let anilist: Int?

  public init(imdb: String? = nil, kinopoisk: Int? = nil, mal: Int? = nil, anilist: Int? = nil) {
    self.imdb = imdb
    self.kinopoisk = kinopoisk
    self.mal = mal
    self.anilist = anilist
  }
}

// MARK: - Details

/// Provider-neutral full media details used by the detail screen.
public struct MediaDetails: Equatable, Hashable, Sendable, Codable {
  public let contentID: ContentID
  public let kind: MediaKind

  public let localizedTitle: String
  public let originalTitle: String
  public let artwork: MediaArtwork
  public let metadata: MediaMetadata
  public let trailerURL: URL?
  /// A provider "trailer" entry that plays through the regular episode pipeline (Anime365 exposes
  /// preview entries with episodeType "preview" — their stream is the trailer). nil for providers
  /// with a direct trailer URL.
  public let trailerEpisodeID: EpisodeID?
  public let seasons: [MediaSeason]
  public let videos: [MediaVideo]
  public let isInWatchlist: Bool?
  public let isSubscribed: Bool?
  /// Library folder membership for this item (bookmark folders that contain it).
  public let bookmarkFolderIDs: [BookmarkFolderID]

  public init(
    contentID: ContentID,
    kind: MediaKind,
    localizedTitle: String,
    originalTitle: String,
    artwork: MediaArtwork,
    metadata: MediaMetadata,
    trailerURL: URL? = nil,
    trailerEpisodeID: EpisodeID? = nil,
    seasons: [MediaSeason] = [],
    videos: [MediaVideo] = [],
    isInWatchlist: Bool? = nil,
    isSubscribed: Bool? = nil,
    bookmarkFolderIDs: [BookmarkFolderID] = []
  ) {
    self.contentID = contentID
    self.kind = kind
    self.localizedTitle = localizedTitle
    self.originalTitle = originalTitle
    self.artwork = artwork
    self.metadata = metadata
    self.trailerURL = trailerURL
    self.trailerEpisodeID = trailerEpisodeID
    self.seasons = seasons
    self.videos = videos
    self.isInWatchlist = isInWatchlist
    self.isSubscribed = isSubscribed
    self.bookmarkFolderIDs = bookmarkFolderIDs
  }

  /// A copy with the trailer URL replaced (used for provider trailer fallbacks).
  public func withTrailer(_ trailerURL: URL?) -> MediaDetails {
    MediaDetails(
      contentID: contentID,
      kind: kind,
      localizedTitle: localizedTitle,
      originalTitle: originalTitle,
      artwork: artwork,
      metadata: metadata,
      trailerURL: trailerURL,
      seasons: seasons,
      videos: videos,
      isInWatchlist: isInWatchlist,
      isSubscribed: isSubscribed,
      bookmarkFolderIDs: bookmarkFolderIDs)
  }

  /// Empty shell for the pre-load state (skeleton hero), identified by the content id.
  public static func placeholder(contentID: ContentID) -> MediaDetails {
    MediaDetails(
      contentID: contentID,
      kind: .unknown,
      localizedTitle: "",
      originalTitle: "",
      artwork: MediaArtwork(small: nil, medium: nil, large: nil, wide: nil),
      metadata: MediaMetadata())
  }
}

public struct MediaSeason: Equatable, Hashable, Sendable, Codable {
  public let id: Int
  public let number: Int
  public let title: String
  public let episodes: [MediaEpisode]

  public init(id: Int, number: Int, title: String, episodes: [MediaEpisode]) {
    self.id = id
    self.number = number
    self.title = title
    self.episodes = episodes
  }
}

public struct MediaEpisode: Equatable, Hashable, Sendable, Codable {
  public let id: EpisodeID
  public let number: Int
  public let title: String
  public let durationSeconds: TimeInterval
  public let thumbnailURL: URL?
  public let watched: Bool
  public let watching: MediaWatchProgress
  public let translations: [MediaTranslation]
  /// Playable renditions (drives the player and downloads for this episode).
  public let files: [PlaybackFile]

  public init(
    id: EpisodeID,
    number: Int,
    title: String,
    durationSeconds: TimeInterval,
    thumbnailURL: URL? = nil,
    watched: Bool = false,
    watching: MediaWatchProgress = MediaWatchProgress(position: 0, duration: 0),
    translations: [MediaTranslation] = [],
    files: [PlaybackFile] = []
  ) {
    self.id = id
    self.number = number
    self.title = title
    self.durationSeconds = durationSeconds
    self.thumbnailURL = thumbnailURL
    self.watched = watched
    self.watching = watching
    self.translations = translations
    self.files = files
  }
}

public struct MediaTranslation: Equatable, Hashable, Sendable, Codable {
  public let id: TranslationID
  public let title: String
  public let author: String?
  public let isDefault: Bool
  public let audioLanguages: [String]
  public let subtitleLanguages: [String]

  public init(
    id: TranslationID,
    title: String,
    author: String? = nil,
    isDefault: Bool = false,
    audioLanguages: [String] = [],
    subtitleLanguages: [String] = []
  ) {
    self.id = id
    self.title = title
    self.author = author
    self.isDefault = isDefault
    self.audioLanguages = audioLanguages
    self.subtitleLanguages = subtitleLanguages
  }
}

/// Movie "video" tracks (movies use videos instead of seasons).
public struct MediaVideo: Equatable, Hashable, Sendable, Codable {
  public let id: Int
  public let number: Int
  public let title: String
  public let thumbnailURL: URL?
  public let durationSeconds: TimeInterval
  public let watched: Bool
  public let watching: MediaWatchProgress
  public let translations: [MediaTranslation]
  /// Playable renditions (movie downloads/playback).
  public let files: [PlaybackFile]

  public init(
    id: Int,
    number: Int,
    title: String,
    thumbnailURL: URL? = nil,
    durationSeconds: TimeInterval,
    watched: Bool = false,
    watching: MediaWatchProgress = MediaWatchProgress(position: 0, duration: 0),
    translations: [MediaTranslation] = [],
    files: [PlaybackFile] = []
  ) {
    self.id = id
    self.number = number
    self.title = title
    self.thumbnailURL = thumbnailURL
    self.durationSeconds = durationSeconds
    self.watched = watched
    self.watching = watching
    self.translations = translations
    self.files = files
  }
}

public struct MediaWatchProgress: Equatable, Hashable, Sendable, Codable {
  public let position: TimeInterval
  public let duration: TimeInterval

  public init(position: TimeInterval, duration: TimeInterval) {
    self.position = position
    self.duration = duration
  }

  public var fraction: Double {
    guard duration > 0 else { return 0 }
    return min(max(position / duration, 0), 1)
  }

  public var isFinished: Bool {
    duration > 0 && position >= duration
  }
}

// MARK: - Playback source

public struct PlaybackSource: Equatable, Sendable {
  public let url: URL
  public let isRemote: Bool
  /// External subtitle file (WebVTT) to attach to the player item; nil when the provider has none.
  public let subtitleURL: URL?
  /// Human-readable label for the stream's audio track (the provider's rendition metadata), used
  /// to label the player's audio option when the media file itself carries no language tag.
  public let audioLanguage: String?

  public init(url: URL, isRemote: Bool, subtitleURL: URL? = nil, audioLanguage: String? = nil) {
    self.url = url
    self.isRemote = isRemote
    self.subtitleURL = subtitleURL
    self.audioLanguage = audioLanguage
  }
}
