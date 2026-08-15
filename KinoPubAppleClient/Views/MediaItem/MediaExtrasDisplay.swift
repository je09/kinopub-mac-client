//
//  MediaExtrasDisplay.swift
//  KinoPubAppleClient
//
//  Render-only Kinopoisk extras (facts / reviews / stills) for the media detail page. The loader
//  maps the transport models into these display values, so the extras views stay provider-type-free.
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
