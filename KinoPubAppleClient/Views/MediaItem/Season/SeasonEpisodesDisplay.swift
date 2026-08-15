//
//  SeasonEpisodesDisplay.swift
//  KinoPubAppleClient
//
//  Render-only data for the standalone season screen's episode grid. Built by `SeasonModel`, which
//  owns the transport DTOs; the grid renders facets (play route, quality downloads) without
//  importing provider types.
//

import SwiftUI
import KinoPubDomain

/// Watch state shown over a season episode thumbnail.
enum SeasonEpisodeWatchState: Equatable {
  case watched
  case partial
  case none
}

/// One episode cell in the season grid.
struct SeasonEpisodeDisplay: Identifiable {
  let id: EpisodeID
  let thumbnail: String
  let title: String
  let watchState: SeasonEpisodeWatchState
  /// Facet: push the episode player (DTO route built by the model).
  let playRoute: (any Hashable)?
  /// Facet: downloadable qualities with the model's start-download action.
  let downloads: [(quality: String, start: () -> Void)]
}
