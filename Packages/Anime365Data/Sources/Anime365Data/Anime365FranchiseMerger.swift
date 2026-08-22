import Foundation
import KinoPubDomain

/// Merges the series of one franchise season into a single continuous episode list.
///
/// The anime365 DB restarts episode numbering for "Part 2" continuations (both parts hold
/// episodes 1..N), so a naive concat duplicates numbers. The merge walks the series in watch
/// order (base first, then the parts) and offsets each following series by the accumulated max:
/// S1 part 1 (1..11) + part 2 (1..12) become 1..23. The merged numbers match the positions of
/// the franchise-wide IMDb entry, which is why the season's IMDb offset (see the app model) maps
/// `offset + number` straight to the episode's title/still.
public enum Anime365FranchiseMerger {
  /// Merges the season's series' episodes (each series' first season) in order into one list.
  /// The result is sorted by the merged number and has no duplicates.
  public static func merge(seriesDetails: [MediaDetails]) -> [MediaEpisode] {
    var merged: [MediaEpisode] = []
    var accumulatedMax = 0
    for details in seriesDetails {
      let episodes = details.seasons.first?.episodes ?? []
      for episode in episodes {
        merged.append(renumbered(episode, offset: accumulatedMax))
      }
      accumulatedMax = merged.map(\.number).max() ?? 0
    }
    return merged.sorted { $0.number < $1.number }
  }

  private static func renumbered(_ episode: MediaEpisode, offset: Int) -> MediaEpisode {
    MediaEpisode(
      id: episode.id,
      number: episode.number + offset,
      title: episode.title,
      durationSeconds: episode.durationSeconds,
      thumbnailURL: episode.thumbnailURL,
      watched: episode.watched,
      watching: episode.watching,
      translations: episode.translations,
      files: episode.files)
  }
}
