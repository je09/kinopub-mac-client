//
//  MediaEpisodesDisplay.swift
//  KinoPubAppleClient
//
//  Render-only data for the series-detail episode shelf (season picker + horizontal episode cards).
//  Built by `MediaItemModel`, which owns the transport DTOs; the section renders facets (routes,
//  action closures, model-built menus) without importing any provider types.
//

import SwiftUI
import KinoPubDomain

/// One episode card in the shelf. Identified by its qualified provider id so the resume auto-scroll
/// and the `ForEach` use the same identity.
struct MediaEpisodeDisplay: Identifiable {
  let id: EpisodeID
  let thumbnail: String
  let overline: String
  let title: String
  /// Duration in seconds (drives the card footnote).
  let duration: Double
  let progress: Double?
  let imdbRating: Double?
  let watched: Bool
  /// kino.pub download-badge key (series id + video/season numbers).
  let downloadItemId: Int
  let downloadVideo: Int?
  let downloadSeason: Int?
  /// Facet: push the episode player. `nil` disables the card.
  let playIntent: PlaybackIntent?
  /// Facet: long-press "Mark as watched/unwatched".
  let toggleWatched: () -> Void
  /// Facet: long-press download submenu (model-built; provider types stay inside).
  let downloadMenu: () -> AnyView
  /// Facet: long-press preview card.
  let preview: () -> AnyView
}

/// One season chip in the picker row.
struct MediaSeasonDisplay: Identifiable, Equatable {
  let number: Int
  let title: String
  var id: Int { number }
}
