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

  /// Maps a transport subtitle entry. Embedded tracks are dropped — AVPlayer already exposes those
  /// through the asset's own media selection; only sideloadable files reach the player's overlay.
  /// Entries without a usable URL are dropped too (the field is empty for some older items).
  public static func mapSubtitle(_ subtitle: Subtitle) -> PlaybackSubtitleTrack? {
    guard !subtitle.embed,
          let url = URL(string: subtitle.url),
          url.scheme == "https" || url.scheme == "http"
    else { return nil }
    return PlaybackSubtitleTrack(
      // The signed URL changes on every media-links fetch, so identity is the stable file path
      // (with the language as a fallback for responses that omit it).
      id: subtitle.file ?? "\(subtitle.lang)-\(url.lastPathComponent)",
      language: subtitle.lang,
      url: url,
      isForced: subtitle.forced ?? false,
      shift: TimeInterval(subtitle.shift))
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
