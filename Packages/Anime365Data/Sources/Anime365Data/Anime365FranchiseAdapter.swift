import Foundation
import Anime365Backend
import KinoPubDomain

/// Anime365 implementation of the domain franchise contract.
///
/// The watch order (anime365 series + Shikimori relations) is resolved by
/// `Anime365WatchingRepository`; this adapter maps it onto the provider-neutral
/// `FranchiseSeason` shape and merges a season's series (base + "Part 2" continuations) into
/// one continuous episode list. The anime365 DB restarts episode numbering for the parts
/// (both parts hold 1..N), which is why the merge offsets each following series by the
/// accumulated max — a data-layer concern, invisible to the presentation.
public final class Anime365FranchiseAdapter: FranchiseProviding, @unchecked Sendable {
  private let watching: Anime365WatchingRepository
  private let catalog: Anime365CatalogAdapter
  /// The chain entries per requested title (the season details need the series ids the chain
  /// resolution produced). Actor-isolated: the watch order resolver is itself an actor and the
  /// lookups may interleave across calls.
  private let state = ChainEntryStore()

  private actor ChainEntryStore {
    var entriesByTitle: [ContentID: [Anime365WatchOrderEntry]] = [:]

    func set(_ entries: [Anime365WatchOrderEntry], for contentID: ContentID) {
      entriesByTitle[contentID] = entries
    }

    func entry(for contentID: ContentID, seasonNumber: Int) -> Anime365WatchOrderEntry? {
      entriesByTitle[contentID]?.first(where: { $0.seasonNumber == seasonNumber })
    }
  }

  public init(watching: Anime365WatchingRepository, catalog: Anime365CatalogAdapter) {
    self.watching = watching
    self.catalog = catalog
  }

  public func franchise(for contentID: ContentID) async -> [FranchiseSeason] {
    guard contentID.provider == .anime365, let id = contentID.integerValue else { return [] }
    let entries = (try? await watching.watchOrder(seriesID: id)) ?? []
    await state.set(entries, for: contentID)
    return entries.compactMap { entry in
      guard let firstID = entry.seriesIDs.first,
            let seasonID = ContentID(provider: .anime365, integerValue: firstID)
      else { return nil }
      return FranchiseSeason(
        number: entry.seasonNumber,
        episodeCount: entry.episodeCount,
        contentID: seasonID)
    }
  }

  public func seasonDetails(contentID: ContentID, season: FranchiseSeason) async -> MediaDetails? {
    let entry = await state.entry(for: contentID, seasonNumber: season.number)
    guard let entry
    else { return nil }
    var seriesDetails: [MediaDetails] = []
    for id in entry.seriesIDs {
      guard let seriesContentID = ContentID(provider: .anime365, integerValue: id) else { continue }
      if let details = try? await catalog.mediaDetails(contentID: seriesContentID) {
        seriesDetails.append(details)
      }
    }
    guard let base = seriesDetails.first else { return nil }
    let episodes = Anime365FranchiseMerger.merge(seriesDetails: seriesDetails)
    let baseSeason = base.seasons.first
    let mergedSeason = MediaSeason(
      id: baseSeason?.id ?? 1,
      number: season.number,
      title: baseSeason?.title ?? "",
      episodes: episodes)
    return MediaDetails(
      contentID: base.contentID,
      kind: base.kind,
      localizedTitle: base.localizedTitle,
      originalTitle: base.originalTitle,
      artwork: base.artwork,
      metadata: base.metadata,
      trailerURL: base.trailerURL,
      trailerEpisodeID: base.trailerEpisodeID,
      seasons: [mergedSeason],
      videos: base.videos,
      isInWatchlist: base.isInWatchlist,
      isSubscribed: base.isSubscribed,
      bookmarkFolderIDs: base.bookmarkFolderIDs)
  }
}
