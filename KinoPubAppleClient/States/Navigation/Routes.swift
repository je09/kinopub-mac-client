//
//  Routes.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 31.07.2023.
//

import Foundation
import KinoPubBackend
import KinoPubDomain

/// A single navigation route type shared by every section's `NavigationStack`.
///
/// Using one element type across all detail stacks is what keeps `NavigationSplitView` happy:
/// when the sidebar swaps the detail column from one section's stack to another, SwiftUI
/// reconciles the column's path against the new one. If the two stacks had *different* path
/// element types it traps with `AnyNavigationPath.Error.comparisonTypeMismatch`. With a single
/// `Route` type the comparison always succeeds, so no per-selection `.id` hack is needed.
enum Route: Hashable {
  /// Provider-qualified detail route used by migrated features.
  case content(ContentID)
  /// A filtered catalog (genre/country/year/etc.) opened from a detail page.
  case filteredCatalog(MediaQuery, String)
  /// A filtered catalog opened from the search browse cards (domain query; the resolver maps it to
  /// the transport filter so the search feature stays backend-free).
  case filteredCatalogQuery(CatalogQuery, String)
  /// A genre catalog with an in-page Movies / TV Shows switcher.
  case genreCatalog(Int, String)
  /// A person search (actor/director): (query, field, title).
  case personSearch(String, String, String)
  /// A single bookmark folder opened from the Bookmarks list or a Home shelf.
  case bookmarkFolder(LibraryFolder)
  case collection(CuratedCollection)
  /// A "see all" grid of already-loaded search results (domain summaries): (items, title).
  case mediaSummaries([MediaSummary], String)
  /// A "see all" grid of people surfaced from a search (Cast & Crew): (people, title). Tapping a
  /// person opens their filmography, like the Cast & Crew on a film page / Apple TV.
  case castCrew([PersonSearchResult], String)
  /// Full application sections opened from Apple TV-style Home browse cards.
  case watching(WatchingTab)
  case bookmarks
  case history
  case downloads
  case sport
  case collections
}

/// Builds provider-qualified content routes from legacy DTOs/ids at the navigation boundary.
/// Lives outside Views so presentation stays free of provider literals.
nonisolated enum MediaRoute {
  static func content(for item: MediaItem) -> Route {
    content(forID: item.id)
  }

  static func content(forID numericID: Int) -> Route {
    let contentID = LegacyMediaIdentity.contentID(for: numericID)
      ?? ContentID(provider: .kinoPub, rawValue: String(numericID))
      ?? ContentID(uncheckedProvider: .kinoPub, rawValue: "0")
    return Route.content(contentID)
  }
}
