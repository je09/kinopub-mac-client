//
//  MediaDownloadMenuBuilder.swift
//  KinoPubAppleClient
//
//  Builds the download menus (hero + episode long-press + previews) from provider-neutral details.
//  All intents flow through `MediaDownloadActions`, so the builder never touches transport types.
//

import SwiftUI
import KinoPubDomain
import KinoPubUI

/// A queued download request the model performs. For providers that resolve file URLs on demand
/// (Anime365), `episodeID`/`contentID` drive the resolution and `files` is empty.
struct MediaDownloadRequest {
  let files: [PlaybackFile]
  let name: String
  let localizedTitle: String
  let originalTitle: String
  let imageUrl: String
  let mediaID: Int
  let video: Int?
  let season: Int?
  let isSeries: Bool
  let file: PlaybackFile
  let contentID: ContentID?
  let episodeID: EpisodeID?

  /// Placeholder for on-demand requests; the model resolves the real URL when it handles the request.
  static let placeholderFile = PlaybackFile(
    quality: "Best quality", qualityID: 0, width: 0, height: 0,
    filePath: nil, httpURL: "", hls4URL: nil)
}

/// Provider-free intents the download menu performs.
struct MediaDownloadActions {
  let downloadStatus: (Int?, Int?) -> LibraryViewState.DownloadStatus
  /// When true, episode files are resolved per request (Anime365) instead of read from details.
  let resolvesFilesOnDemand: Bool
  let start: (MediaDownloadRequest) -> Void
  let downloadSeason: (MediaSeason, String?) -> Void
}

/// Download menu content for the media detail page.
struct MediaDownloadMenuBuilder {
  let details: MediaDetails?
  let actions: MediaDownloadActions

  /// Long-press download submenu for one episode.
  func episodeDownloadMenu(seasonNumber: Int, episodeNumber: Int) -> some View {
    guard let season = details?.seasons.first(where: { $0.number == seasonNumber }),
          let episode = season.episodes.first(where: { $0.number == episodeNumber })
    else { return AnyView(EmptyView()) }
    return AnyView(episodeDownloadMenu(episode, in: season))
  }

  /// Long-press preview card for one episode.
  func episodePreviewContent(seasonNumber: Int, episodeNumber: Int, progress: Double?) -> some View {
    guard let season = details?.seasons.first(where: { $0.number == seasonNumber }),
          let episode = season.episodes.first(where: { $0.number == episodeNumber })
    else { return AnyView(EmptyView()) }
    return AnyView(
      EpisodeCard(
        imageURL: episode.thumbnailURL?.absoluteString ?? "",
        overline: "\(("Episode".localized)) \(episode.number)",
        title: episode.title,
        footnote: Swift.Duration.seconds(max(episode.durationSeconds, 60)).formatted(
          .units(allowed: [.minutes], width: .abbreviated)),
        progress: progress
      )
      .padding(14)
      .background(Color.KinoPub.background))
  }

  /// Hero download menu: per-season episode lists with per-quality choices for series, plain
  /// quality buttons for movies. Providers that resolve files on demand (Anime365) get a single
  /// download action per title/episode — the best rendition the embed exposes.
  func heroDownloadMenu() -> some View {
    if let details, details.kind.isSeries, !details.seasons.isEmpty {
      return AnyView(
        ForEach(details.seasons, id: \.number) { season in
          Menu("\(("Season".localized)) \(season.number)") {
            seasonDownloadMenu(season)
            ForEach(season.episodes, id: \.id) { episode in
              episodeDownloadSubmenu(episode, in: season)
            }
          }
        })
    }
    return AnyView(
      Group {
        switch actions.downloadStatus(nil, nil) {
        case .downloaded:
          Label("Downloaded".localized, systemImage: "checkmark.circle.fill")
        case .downloading:
          Label("Downloading…".localized, systemImage: "arrow.down.circle")
        case .none:
          if actions.resolvesFilesOnDemand {
            Button {
              actions.start(MediaDownloadRequest(
                files: [],
                name: details?.localizedTitle ?? "",
                localizedTitle: details?.localizedTitle ?? "",
                originalTitle: details?.originalTitle ?? "",
                imageUrl: details?.artwork.small?.absoluteString ?? "",
                mediaID: details?.contentID.integerValue ?? 0,
                video: nil,
                season: nil,
                isSeries: false,
                file: Self.onDemandFile,
                contentID: details?.contentID,
                episodeID: nil))
            } label: {
              Label("Download".localized, systemImage: "arrow.down.circle")
            }
          } else {
            qualityButtons(for: movieFiles, name: details?.localizedTitle ?? "")
          }
        }
      })
  }

  private var movieFiles: [PlaybackFile] {
    details?.videos.first?.files ?? []
  }

  private static var onDemandFile: PlaybackFile { MediaDownloadRequest.placeholderFile }

  private func episodeDownloadSubmenu(_ episode: MediaEpisode, in season: MediaSeason) -> some View {
    let title = Self.episodeMenuTitle(episode, in: season)
    switch actions.downloadStatus(episode.number, season.number) {
    case .downloaded:
      return AnyView(Label(title, systemImage: "checkmark.circle.fill"))
    case .downloading:
      return AnyView(Label(title, systemImage: "arrow.down.circle"))
    case .none:
      if actions.resolvesFilesOnDemand {
        return AnyView(Button {
          actions.start(MediaDownloadRequest(
            files: [],
            name: "S\(season.number)E\(episode.number)",
            localizedTitle: details?.localizedTitle ?? title,
            originalTitle: episode.title,
            imageUrl: episode.thumbnailURL?.absoluteString
              ?? details?.artwork.small?.absoluteString ?? "",
            mediaID: details?.contentID.integerValue ?? 0,
            video: episode.number,
            season: season.number,
            isSeries: true,
            file: Self.onDemandFile,
            contentID: details?.contentID,
            episodeID: episode.id))
        } label: {
          Label("Download".localized, systemImage: "arrow.down.circle")
        })
      }
      return AnyView(Menu(title) {
        qualityButtons(for: episode.files, name: "S\(season.number)E\(episode.number)", episode: episode, season: season)
      })
    }
  }

  private static func episodeMenuTitle(_ episode: MediaEpisode, in season: MediaSeason) -> String {
    let code = "S\(season.number)E\(episode.number)"
    let name = episode.title.trimmingCharacters(in: .whitespaces)
    return name.isEmpty ? code : "\(code) · \(name)"
  }

  private func seasonDownloadMenu(_ season: MediaSeason) -> some View {
    if actions.resolvesFilesOnDemand {
      return AnyView(Button {
        actions.downloadSeason(season, nil)
      } label: {
        Label("Download whole season".localized, systemImage: "square.and.arrow.down.on.square")
      })
    }
    let qualities = SeasonDownloadManager.availableQualities(in: season)
    return AnyView(Menu {
      Button("Best quality".localized) {
        actions.downloadSeason(season, nil)
      }
      ForEach(qualities, id: \.self) { quality in
        Button(quality) {
          actions.downloadSeason(season, quality)
        }
      }
    } label: {
      Label("Download whole season".localized, systemImage: "square.and.arrow.down.on.square")
    })
  }

  /// One file per quality label (mirrors the transport `dedupedByQuality` behaviour).
  private static func dedupedByQuality(_ files: [PlaybackFile]) -> [PlaybackFile] {
    var seen = Set<String>()
    return files.filter { seen.insert($0.quality).inserted }
  }

  private func qualityButtons(
    for files: [PlaybackFile],
    name: String,
    episode: MediaEpisode? = nil,
    season: MediaSeason? = nil
  ) -> some View {
    ForEach(Self.dedupedByQuality(files), id: \.qualityID) { file in
      Button(file.quality) {
        actions.start(MediaDownloadRequest(
          files: files,
          name: name,
          localizedTitle: details?.localizedTitle ?? name,
          originalTitle: episode?.title ?? details?.originalTitle ?? name,
          imageUrl: episode?.thumbnailURL?.absoluteString
            ?? details?.artwork.small?.absoluteString ?? "",
          mediaID: details?.contentID.integerValue ?? 0,
          video: episode?.number,
          season: season?.number,
          isSeries: episode != nil,
          file: file,
          contentID: details?.contentID,
          episodeID: episode?.id))
      }
    }
  }

  private func episodeDownloadMenu(_ episode: MediaEpisode, in season: MediaSeason) -> some View {
    switch actions.downloadStatus(episode.number, season.number) {
    case .downloaded:
      return AnyView(Label("Downloaded".localized, systemImage: "checkmark.circle.fill"))
    case .downloading:
      return AnyView(Label("Downloading…".localized, systemImage: "arrow.down.circle"))
    case .none:
      if actions.resolvesFilesOnDemand {
        return AnyView(Button {
          actions.start(MediaDownloadRequest(
            files: [],
            name: "S\(season.number)E\(episode.number)",
            localizedTitle: details?.localizedTitle ?? "",
            originalTitle: episode.title,
            imageUrl: episode.thumbnailURL?.absoluteString
              ?? details?.artwork.small?.absoluteString ?? "",
            mediaID: details?.contentID.integerValue ?? 0,
            video: episode.number,
            season: season.number,
            isSeries: true,
            file: Self.onDemandFile,
            contentID: details?.contentID,
            episodeID: episode.id))
        } label: {
          Label("Download".localized, systemImage: "arrow.down.circle")
        })
      }
      return AnyView(Menu {
        qualityButtons(for: episode.files, name: "S\(season.number)E\(episode.number)", episode: episode, season: season)
      } label: {
        Label("Download".localized, systemImage: "arrow.down.circle")
      })
    }
  }
}
