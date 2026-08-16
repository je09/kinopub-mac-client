import Foundation
import Anime365Backend
import KinoPubDomain

/// Maps Anime365 transport DTOs to provider-neutral domain values (ADR-0003: ids are `.anime365`,
/// `myAnimeListId` is kept as the external reference; malformed values become nil or a default).
public nonisolated enum Anime365Mapper {
  // MARK: - Series → MediaSummary

  public static func summary(from series: Series) -> MediaSummary? {
    guard let contentID = ContentID(provider: .anime365, integerValue: series.id),
          let title = Self.title(of: series)
    else { return nil }
    return MediaSummary(
      id: contentID,
      title: title,
      year: series.year ?? 0,
      type: Self.kind(from: series.type).rawTypeValue,
      cast: "",
      director: "",
      genres: series.typeTitle.map { [Genre(id: 0, title: $0)].compactMap { $0 } } ?? [],
      posters: PosterSet(
        small: series.posterUrlSmall ?? "",
        medium: series.posterUrl ?? "",
        wide: nil),
      kinopoiskRating: nil,
      imdbRating: nil)
  }

  // MARK: - Series → MediaDetails

  public static func details(
    from series: Series,
    episodes: [Episode],
    durationsByEpisode: [Int: TimeInterval] = [:],
    watchedCount: Int? = nil
  ) -> MediaDetails? {
    guard let contentID = ContentID(provider: .anime365, integerValue: series.id),
          let title = Self.title(of: series)
    else { return nil }
    // The API has no per-episode thumbnails; the series poster fills the episode cards.
    let poster = Self.url(series.posterUrl) ?? Self.url(series.posterUrlSmall)
    // The site tracks the watched state as a per-series count ("N / total"): the first N episodes
    // of the series (sorted by number) are watched. Per-series counts stay correct through the
    // franchise part merge (each part keeps its own count).
    let tvEpisodes = episodes.filter { Self.isEpisodeType($0.episodeType) }
    let ordered = tvEpisodes
      .compactMap { episode(from: $0, posterURL: poster, duration: durationsByEpisode[$0.id]) }
      .sorted { ($0.number, Self.leadingNumber($0.title)) < ($1.number, Self.leadingNumber($1.title)) }
    let watchedEpisodeIDs: Set<Int> = {
      guard let watchedCount, watchedCount > 0 else { return [] }
      return Set(ordered.prefix(watchedCount).compactMap { $0.id.integerValue })
    }()
    let season = MediaSeason(
      id: 1,
      number: Self.seasonNumber(of: series) ?? 1,
      title: title,
      episodes: ordered.map { episode in
        guard let numericID = episode.id.integerValue, watchedEpisodeIDs.contains(numericID) else {
          return episode
        }
        return MediaEpisode(
          id: episode.id,
          number: episode.number,
          title: episode.title,
          durationSeconds: episode.durationSeconds,
          thumbnailURL: episode.thumbnailURL,
          watched: true,
          watching: episode.watching,
          translations: episode.translations,
          files: episode.files)
      })
    // Preview entries ("Трейлер", episodeType "preview") are the provider's trailer: kept out of
    // the episode shelf but exposed as the trailer source (resolved through the episode pipeline).
    let trailerEpisode = episodes
      .filter { $0.episodeType == "preview" }
      .first
    let trailerEpisodeID = trailerEpisode
      .flatMap { EpisodeID(provider: .anime365, integerValue: $0.id) }
    let kind = Self.kind(from: series.type)
    // Episode durations come from the translations list; the metadata carries the average and
    // the total so the info block shows "≈ 24 min" for both series and movies.
    let episodeDurations = episodes.compactMap { durationsByEpisode[$0.id] }
    let totalDuration: TimeInterval? =
      episodeDurations.isEmpty ? nil : episodeDurations.reduce(0, +)
    let averageDuration: TimeInterval? = episodeDurations.isEmpty
      ? nil
      : episodeDurations.reduce(0, +) / Double(episodeDurations.count)
    return MediaDetails(
      contentID: contentID,
      kind: kind,
      localizedTitle: title,
      originalTitle: Self.romajiTitle(of: series) ?? title,
      artwork: MediaArtwork(
        small: Self.url(series.posterUrlSmall),
        medium: Self.url(series.posterUrl),
        large: nil,
        wide: nil),
      metadata: MediaMetadata(
        year: series.year,
        plot: series.descriptions?.first?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
        genres: series.genres?.compactMap { $0.title } ?? [],
        durationSeconds: totalDuration,
        averageDurationSeconds: averageDuration,
        // The live API signals completion via `isAiring` (0 = finished); when unknown, an aired
        // episode count at/over the declared total also implies completion.
        finished: Self.isFinished(series: series, episodeCount: episodes.count),
        rating: series.worldArtScore,
        malRating: series.myAnimeListScore,
        externalIDs: ExternalMediaIDs(
          imdb: series.imdbId.flatMap { $0 > 0 ? String($0) : nil },
          mal: series.myAnimeListId,
          anilist: series.anilistId)),
      trailerEpisodeID: trailerEpisodeID,
      seasons: season.episodes.isEmpty ? [] : [season],
      isInWatchlist: nil,
      isSubscribed: (series.isActive ?? 0) > 0 ? true : nil)
  }

  /// Whether an episode entry is a real episode. OVA/ONA/movie/special series carry matching
  /// episode types ("ova", "movie", …); only the OP/ED/trailer extras ("opening", "ending",
  /// "other", "preview") are not episodes. Missing types count as episodes (legacy rows).
  public static func isEpisodeType(_ type: String?) -> Bool {
    guard let type else { return true }
    return type != "opening" && type != "ending" && type != "other" && type != "preview"
  }

  // MARK: - Episode → MediaEpisode

  public static func episode(
    from episode: Episode,
    posterURL: URL? = nil,
    duration: TimeInterval? = nil,
    watched: Bool = false
  ) -> MediaEpisode? {
    guard let episodeID = EpisodeID(provider: .anime365, integerValue: episode.id) else { return nil }
    guard Self.isEpisodeType(episode.episodeType) else { return nil }
    // The live API leaves episodeTitle empty and puts the label in episodeFull ("1 серия").
    let title = (episode.episodeTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let label = (episode.episodeFull ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty || !label.isEmpty else { return nil }
    return MediaEpisode(
      id: episodeID,
      number: Int(episode.episodeInt ?? 0),
      title: title.isEmpty ? label : title,
      durationSeconds: duration ?? 0,
      thumbnailURL: posterURL,
      watched: watched,
      watching: MediaWatchProgress(position: 0, duration: 0),
      files: [])
  }

  // MARK: - Video → PlaybackFile

  public static func playbackFiles(from video: Video) -> [PlaybackFile] {
    // The urlList also carries torrent magnets; only http(s) URLs are streamable.
    let urls = (video.urlList ?? []).filter {
      $0.hasPrefix("http://") || $0.hasPrefix("https://")
    }
    return urls.enumerated().compactMap { index, url in
      PlaybackFile(
        quality: video.filename ?? "video-\(index)",
        qualityID: index,
        width: 0,
        height: 0,
        filePath: nil,
        httpURL: url,
        hls4URL: nil)
    }
  }

  // MARK: - Helpers

  /// Anime movies have `type: "movie"`; series are "tv"/"ona"/"ova"/"special". Everything else
  /// (an unknown type) is treated as a series to avoid hiding a title's episodes.
  static func kind(from type: String?) -> MediaKind {
    switch type {
    case "movie": return .movie
    case "tv", "ona", "ova", "special", "anime": return .anime
    default: return .anime
    }
  }

  /// Prefers the Russian title, then the original, then any other language, then the type title.
  /// The leading integer of a label ("10 серия" → 10); a numeric fallback when `episodeInt` is
  /// missing so "10 серия" sorts after "2 серия" instead of lexicographically before it.
  static func leadingNumber(_ label: String) -> Int {
    let digits = label.prefix { $0.isNumber }
    return Int(digits) ?? 0
  }

  /// The season number from the title. Anime365 keeps each season as its own series and encodes
  /// the season in the title ("… 3 сезон", "Mushoku Tensei III", "… 2nd Season") — the `season`
  /// field is the airing quarter, not the season number.
  static func seasonNumber(of series: Series) -> Int? {
    let ru = series.titles?["ru"] ?? ""
    if let match = ru.range(of: #"(\d+)\s*сезон"#, options: .regularExpression),
       let number = Int(ru[match].filter(\.isNumber)), number > 0 {
      return number
    }
    let romaji = series.titles?["romaji"] ?? series.titles?["en"] ?? ""
    if let match = romaji.range(of: #"\b(IV|IX|V?I{1,3}|X)\b"#, options: .regularExpression) {
      let numeral = romaji[match].uppercased()
      let map: [String: Int] = ["I": 1, "II": 2, "III": 3, "IV": 4, "V": 5,
                                "VI": 6, "VII": 7, "VIII": 8, "IX": 9, "X": 10]
      if let number = map[numeral] { return number }
    }
    if let match = romaji.range(of: #"(?i)season\s+(\d+)"#, options: .regularExpression),
       let number = Int(romaji[match].filter(\.isNumber)) {
      return number
    }
    return nil
  }

  /// Episode id → runtime (seconds) from the translations list; prefers an active translation.
  static func durationsByEpisode(from translations: [Translation]) -> [Int: TimeInterval] {
    var durations: [Int: TimeInterval] = [:]
    for translation in translations {
      guard let episodeID = translation.episodeId, let duration = translation.duration else { continue }
      if durations[episodeID] == nil || (translation.isActive == 1 && durations[episodeID] == nil) {
        durations[episodeID] = duration
      }
    }
    return durations
  }

  /// Whether the series has concluded. `isAiring: 0` is the reliable signal; when missing, a
  /// non-zero declared episode count met by the actual episode list also marks it finished.
  static func isFinished(series: Series, episodeCount: Int) -> Bool? {
    if let isAiring = series.isAiring { return isAiring == 0 }
    if let total = series.numberOfEpisodes, total > 0, episodeCount >= total { return true }
    return nil
  }

  /// The romaji/English title — the key used for external lookups (IMDb search, AniList). The live
  /// API stores it under `titles["romaji"]` (older entries may use "original"/"en").
  static func romajiTitle(of series: Series) -> String? {
    let candidate =
      series.titles?["romaji"]
      ?? series.titles?["original"]
      ?? series.titles?["en"]
    let trimmed = (candidate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  static func title(of series: Series) -> String? {
    let candidate =
      series.titles?["ru"]
      ?? series.titles?["original"]
      ?? series.titles?.values.first
      ?? series.typeTitle
    let trimmed = (candidate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  private static func url(_ string: String?) -> URL? {
    guard let string = string?.trimmingCharacters(in: .whitespacesAndNewlines),
          !string.isEmpty,
          let url = URL(string: string),
          url.scheme == "https" || url.scheme == "http"
    else { return nil }
    return url
  }
}
