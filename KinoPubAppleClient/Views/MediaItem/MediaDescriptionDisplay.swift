//
//  MediaDescriptionDisplay.swift
//  KinoPubAppleClient
//
//  DTO-free display value for the plot/description block. Genre chips carry either a navigation
//  route or a precomputed sidebar action; provider/DTO knowledge stays in the model.
//

import Foundation

struct MediaDescriptionDisplay {
  struct Facet: Identifiable {
    let id: Int
    let title: String
    let route: (any Hashable)?
    let action: (() -> Void)?
  }

  let plot: String
  let genres: [Facet]
}
