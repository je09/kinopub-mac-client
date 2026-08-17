//
//  MediaExtrasTypes.swift
//  KinoPubAppleClient
//
//  Provider-neutral supplementary content (facts / reviews / crew / stills) for the media detail
//  page. The provider adapter maps its transport models into these values, so the loader and the
//  extras views never see provider DTOs.
//

import Foundation

/// A single trivia fact / goof card.
struct MediaFact: Identifiable, Hashable {
  let id: String
  let text: String
  let isBlooper: Bool
}

/// One user review.
struct MediaReview: Identifiable, Hashable {
  let id: String
  let type: String?
  let date: String?
  let author: String?
  let title: String?
  let body: String?
}

/// The review page payload (only what the views render).
struct MediaReviewsSummary: Hashable {
  let items: [MediaReview]
}

/// A still / promotional image.
struct MediaStill: Identifiable, Hashable {
  let id: String
  let imageUrl: String?
  let previewUrl: String?
  /// Landscape/backdrop hint (width ÷ height); the still shelf sorts backdrops first.
  var aspect: Double? = nil
}

/// Render-only crew member for the Cast & Crew shelf/modal.
struct CastCrewMember: Identifiable, Hashable {
  let id: Int
  let displayName: String
  let professionKey: String
  let professionText: String?
  let posterUrl: String?
  /// The character played (actors).
  let role: String?
}