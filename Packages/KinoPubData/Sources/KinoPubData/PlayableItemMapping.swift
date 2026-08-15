import Foundation
import KinoPubBackend
import KinoPubDomain

/// Maps the kino.pub transport playables (movie / series episode) into the provider-neutral
/// `PlaybackItem` the player consumes. Transport-specific fields (numeric media id, trailer URL)
/// are carried as documented transitional data for the signed-URL refresh.
public enum PlayableItemMapping {
  /// A movie (or any whole-item playable).
  public static func map(_ item: MediaItem) -> PlaybackItem? {
    guard let contentID = ContentID(provider: .kinoPub, integerValue: item.id) else { return nil }
    return PlaybackItem(
      contentID: contentID,
      transportID: item.videos?.first?.id ?? item.id,
      episodeID: nil,
      episodeNumber: nil,
      seasonNumber: nil,
      title: item.localizedTitle,
      subtitle: nil,
      files: item.files.map(mapFile),
      trailerURL: item.trailer?.url,
      isThreeDimensional: item.type.lowercased() == "3d")
  }

  /// A series episode with its parent context (fills the episode's playback metadata).
  public static func map(_ episode: Episode, in item: MediaItem) -> PlaybackItem? {
    guard let contentID = ContentID(provider: .kinoPub, integerValue: item.id),
          let episodeID = EpisodeID(provider: .kinoPub, integerValue: episode.id)
    else { return nil }
    let seasonNumber: Int = (item.seasons?.first {
      $0.episodes.contains(where: { $0.id == episode.id })
    }?.number).flatMap { $0 } ?? (episode.seasonNumber ?? 0)
    let subtitle = "S\(seasonNumber)E\(episode.number) · \(episode.fixedTitle)"
    return PlaybackItem(
      contentID: contentID,
      transportID: episode.id,
      episodeID: episodeID,
      episodeNumber: episode.number,
      seasonNumber: seasonNumber,
      title: item.localizedTitle,
      subtitle: subtitle,
      files: episode.files.map(mapFile),
      trailerURL: item.trailer?.url,
      isThreeDimensional: false)
  }

  /// Maps a transport file rendition (used by the downloads playable path).
  public static func mapFile(_ file: FileInfo) -> PlaybackFile {
    PlaybackFile(
      quality: file.quality,
      qualityID: file.qualityID,
      width: file.w,
      height: file.h,
      filePath: file.file,
      httpURL: file.url.http,
      hls4URL: file.url.hls4.isEmpty ? nil : file.url.hls4)
  }
}

/// Domain-based builders used by the detail model once it drops its transport facade.
public extension PlayableItemMapping {
  /// A movie (or whole-item playable) from the domain details.
  static func map(details: MediaDetails, trailerURL: String? = nil) -> PlaybackItem? {
    guard let transportID = details.videos.first?.id ?? details.contentID.integerValue else { return nil }
    return PlaybackItem(
      contentID: details.contentID,
      transportID: transportID,
      episodeID: nil,
      episodeNumber: nil,
      seasonNumber: nil,
      title: details.localizedTitle,
      subtitle: nil,
      files: details.videos.first?.files ?? [],
      // An explicit trailer wins (the model passes the effective URL incl. the IMDb fallback).
      trailerURL: trailerURL ?? details.trailerURL?.absoluteString,
      isThreeDimensional: details.kind == .threeD)
  }

  /// A series episode from the domain details. `episodeTitle` overrides the episode label for the
  /// player's subtitle line (Anime365 labels are generic "1 серия"; the real title comes from IMDb).
  static func map(
    episode: MediaEpisode,
    seasonNumber: Int,
    details: MediaDetails,
    episodeTitle: String? = nil
  ) -> PlaybackItem? {
    guard let transportID = episode.id.integerValue else { return nil }
    let displayTitle = episodeTitle ?? episode.title
    return PlaybackItem(
      contentID: details.contentID,
      transportID: transportID,
      episodeID: episode.id,
      episodeNumber: episode.number,
      seasonNumber: seasonNumber,
      title: details.localizedTitle,
      subtitle: "S\(seasonNumber)E\(episode.number) · \(displayTitle)",
      files: episode.files,
      trailerURL: details.trailerURL?.absoluteString,
      isThreeDimensional: false)
  }
}
