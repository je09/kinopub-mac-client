import Foundation
import KinoPubBackend
import KinoPubDomain

/// Maps kino.pub transport DTOs to provider-neutral domain values. Validation happens here, at the
/// data boundary, so Presentation never sees malformed wire values.
public nonisolated enum KinoPubMediaMapper {
  public static func mapDetails(_ dto: MediaItem) -> MediaDetails? {
    guard let contentID = ContentID(provider: .kinoPub, integerValue: dto.id) else { return nil }
    let kind = MediaKind(rawType: dto.type)

    let artwork = MediaArtwork(
      small: Self.url(dto.posters.small),
      medium: Self.url(dto.posters.medium),
      large: Self.url(dto.posters.big),
      wide: Self.url(dto.posters.wide ?? ""))

    let metadata = MediaMetadata(
      year: dto.year > 0 ? dto.year : nil,
      plot: dto.plot.isEmpty ? nil : dto.plot,
      cast: dto.cast.isEmpty ? nil : dto.cast,
      director: dto.director.isEmpty ? nil : dto.director,
      genres: dto.genres.compactMap(\.title),
      countries: dto.countries.map(\.title),
      genreFacets: dto.genres.compactMap { genre in
        genre.title.map { MediaFacet(id: genre.id, title: $0) }
      },
      countryFacets: dto.countries.map { MediaFacet(id: $0.id, title: $0.title) },
      durationSeconds: dto.duration.total > 0 ? dto.duration.total : nil,
      averageDurationSeconds: dto.duration.average > 0 ? dto.duration.average : nil,
      imdbVotes: dto.imdbVotes,
      kinopoiskVotes: dto.kinopoiskVotes,
      finished: dto.finished,
      rating: dto.imdbRating ?? dto.kinopoiskRating,
      ratingVotes: dto.imdbVotes ?? dto.kinopoiskVotes,
      imdbRating: dto.imdbRating,
      kinopoiskRating: dto.kinopoiskRating,
      kinopubRating: dto.ratingPercentage > 0 ? dto.ratingPercentage / 10.0 : nil,
      quality: dto.quality,
      hasAC3: (dto.ac3 ?? 0) > 0,
      voice: dto.voice,
      externalIDs: ExternalMediaIDs(
        imdb: dto.imdb.map(String.init),
        kinopoisk: dto.kinopoisk))

    let seasons = (dto.seasons ?? []).compactMap { season -> MediaSeason? in
      let episodes = season.episodes.compactMap { episode -> MediaEpisode? in
        guard let episodeID = EpisodeID(provider: .kinoPub, integerValue: episode.id) else {
          return nil
        }
        return MediaEpisode(
          id: episodeID,
          number: episode.number,
          title: episode.fixedTitle,
          durationSeconds: TimeInterval(episode.duration),
          thumbnailURL: Self.url(episode.thumbnail),
          watched: episode.isWatched,
          watching: MediaWatchProgress(
            position: TimeInterval(episode.watching.time),
            duration: TimeInterval(episode.duration)),
          files: episode.files.map(PlayableItemMapping.mapFile))
      }
      return MediaSeason(
        id: season.id,
        number: season.number,
        title: season.fixedTitle,
        episodes: episodes)
    }

    let videos = (dto.videos ?? []).map { video in
      MediaVideo(
        id: video.id,
        number: video.number,
        title: video.title,
        thumbnailURL: Self.url(video.thumbnail),
        durationSeconds: TimeInterval(video.duration),
        watched: video.isWatched,
        watching: MediaWatchProgress(
          position: TimeInterval(video.watching.time),
          duration: TimeInterval(video.duration)),
        files: video.files.map(PlayableItemMapping.mapFile))
    }

    return MediaDetails(
      contentID: contentID,
      kind: kind,
      localizedTitle: dto.localizedTitle,
      originalTitle: dto.originalTitle,
      artwork: artwork,
      metadata: metadata,
      trailerURL: Self.url(dto.trailer?.url ?? ""),
      seasons: seasons,
      videos: videos,
      isInWatchlist: dto.inWatchlist,
      isSubscribed: dto.subscribed,
      bookmarkFolderIDs: (dto.bookmarks ?? []).compactMap {
        BookmarkFolderID(provider: .kinoPub, integerValue: $0.id)
      })
  }

  private static func url(_ value: String) -> URL? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    return URL(string: trimmed).flatMap {
      $0.scheme == "https" || $0.scheme == "http" ? $0 : nil
    }
  }
}
