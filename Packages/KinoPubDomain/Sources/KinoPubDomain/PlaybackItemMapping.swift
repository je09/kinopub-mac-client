import Foundation

/// Provider-neutral builders from the domain details/episodes to the player's `PlaybackItem`.
/// The presentation depends on this projection only; provider transport mapping stays in the data
/// layer (where the DTOs are known).
public enum PlaybackItemMapping {
  /// A movie (or whole-item playable) from the domain details.
  public static func map(details: MediaDetails, trailerURL: String? = nil) -> PlaybackItem? {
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
  /// player's subtitle line (providers with generic "1 серия" labels pass the real title).
  public static func map(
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
