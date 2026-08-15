//
//  SeasonModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 4.11.2023.
//

import Foundation
import KinoPubBackend
import KinoPubKit
import OSLog
import KinoPubLogging

class SeasonModel: ObservableObject {
  
  public var season: Season
  public var linkProvider: NavigationLinkProvider
  private let downloadManager: DownloadManager<DownloadMeta>
  
  init(
    season: Season,
    linkProvider: NavigationLinkProvider,
    downloadManager: DownloadManager<DownloadMeta>
  ) {
    self.season = season
    self.linkProvider = linkProvider
    self.downloadManager = downloadManager
  }
  
  func filledEpisode(_ episode: Episode) -> Episode {
    let episode = episode
    episode.seasonNumber = season.number
    episode.mediaId = season.mediaId
    return episode
  }
  
  /// Builds a `DownloadMeta` for a single episode. Mirrors the shape used by
  /// `MediaItem.downloadableItems` (name "S{season}E{episode}", per-episode files & watching metadata)
  /// but only depends on data that is available from a `Season`/`Episode`.
  func downloadMeta(for episode: Episode) -> DownloadMeta {
    let name = "S\(season.number)E\(episode.number)"
    return DownloadMeta(
      id: episode.id,
      files: episode.files,
      originalTitle: name,
      localizedTitle: episode.fixedTitle,
      imageUrl: episode.thumbnail,
      metadata: WatchingMetadata(
        id: season.mediaId ?? episode.id,
        video: episode.number,
        season: season.number))
  }
  
  func startDownload(episode: Episode, file: FileInfo) {
    guard let url = URL(string: file.url.http) else {
      Logger.app.error("[DOWNLOAD] Invalid download url for episode \(episode.id)")
      return
    }
    _ = downloadManager.startDownload(url: url, withMetadata: downloadMeta(for: episode))
  }

  // MARK: - Season grid (domain render data)

  /// Episode cells for the season grid. The model builds the DTO play route and quality downloads
  /// so the views stay provider-type-free.
  func episodeDisplays() -> [SeasonEpisodeDisplay] {
    let queue = season.episodes.map { filledEpisode($0) }
    return season.episodes.map { episode in
      let watchState: SeasonEpisodeWatchState =
        episode.isWatched ? .watched : (episode.watching.time > 0 ? .partial : .none)
      return SeasonEpisodeDisplay(
        id: LegacyMediaIdentity.episodeID(for: episode.id),
        thumbnail: episode.thumbnail,
        title: episode.fixedTitle,
        watchState: watchState,
        playRoute: linkProvider.episodePlayer(for: filledEpisode(episode), queue: queue),
        downloads: episode.files.dedupedByQuality.map { file in
          (quality: file.quality, start: { [weak self] in self?.startDownload(episode: episode, file: file) })
        })
    }
  }
}
