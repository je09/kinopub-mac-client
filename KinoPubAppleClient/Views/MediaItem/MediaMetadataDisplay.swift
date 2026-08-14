//
//  MediaMetadataDisplay.swift
//  KinoPubAppleClient
//
//  DTO-free display value for the metadata section. The section renders plain values and either a
//  navigation route or a precomputed facet action; provider/DTO knowledge stays in the model.
//

import Foundation

struct MediaMetadataDisplay {
  struct Facet: Identifiable {
    let id: Int
    let title: String
    /// Non-sidebar destination (pushed as a NavigationLink inside the section's stack).
    let route: (any Hashable)?
    /// Sidebar deep-link action (selects a Library category with a pending filter).
    let action: (() -> Void)?
  }

  struct Ratings {
    let kinopubScore: Double?
    let kinopubVotes: Int
    let imdbScore: Double?
    let imdbVotes: Int?
    let kinopoiskScore: Double?
    let kinopoiskVotes: Int?
  }

  let year: Int?
  let yearFacet: Facet?
  let countries: [Facet]
  let directors: [Facet]
  let ratings: Ratings
  let isSeries: Bool
  let status: String?
  let totalText: String?
  let durationText: String
  let voice: String?
}
