//
//  MediaDescriptionDisplay.swift
//  KinoPubAppleClient
//
//  DTO-free display value for the plot/description block. Genre chips carry either a navigation
//  route or a precomputed sidebar action; provider/DTO knowledge stays in the model.
//

import Foundation
import KinoPubDomain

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

extension MediaDescriptionDisplay {
  /// Builds the display from the provider-neutral details. Genre chips resolve to either a
  /// navigation route (non-sidebar) or a deep-link action (sidebar) via the supplied closures.
  static func make(
    details: MediaDetails,
    usesSidebar: Bool,
    openSection: @escaping (MediaQuery) -> Void,
    genreRoute: @escaping (MediaFacet) -> (any Hashable)?
  ) -> MediaDescriptionDisplay {
    let genres = details.metadata.genreFacets.enumerated().compactMap {
      (index: Int, genre: MediaFacet) -> Facet? in
      let title = genre.title.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !title.isEmpty else { return nil }
      let action: (() -> Void)? = usesSidebar
        ? { openSection(MediaQuery(kind: details.kind, genre: String(genre.id))) }
        : nil
      return Facet(
        id: index,
        title: title,
        route: usesSidebar ? nil : genreRoute(genre),
        action: action)
    }
    return MediaDescriptionDisplay(
      plot: details.metadata.plot ?? "",
      genres: genres)
  }
}
