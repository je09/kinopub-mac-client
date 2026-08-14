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
  case seasons([Season])
  case season(Season)
  case player(any PlayableItem)
  /// An episode player with its in-order queue, used for next/previous and autoplay.
  case episodePlayer(Episode, [Episode])
  case trailerPlayer(any PlayableItem)
  /// A filtered catalog (genre/country/year/etc.) opened from a detail page.
  case filteredCatalog(MediaItemsFilter, String)
  /// A filtered catalog opened from the search browse cards (domain query; the resolver maps it to
  /// the transport filter so the search feature stays backend-free).
  case filteredCatalogQuery(CatalogQuery, String)
  /// A genre catalog with an in-page Movies / TV Shows switcher.
  case genreCatalog(Int, String)
  /// A person search (actor/director): (query, field, title).
  case personSearch(String, String, String)
  case bookmark(Bookmark)
  case collection(CuratedCollection)
  /// A "see all" grid of already-loaded transport items (Home shelves, Related): (items, title).
  case mediaList([MediaItem], String)
  /// A "see all" grid of already-loaded search results (domain summaries): (items, title).
  case mediaSummaries([MediaSummary], String)
  /// A "see all" grid of people surfaced from a search (Cast & Crew): (people, title). Tapping a
  /// person opens their filmography, like the Cast & Crew on a film page / Apple TV.
  case castCrew([PersonSearchResult], String)
  /// Full application sections opened from Apple TV-style Home browse cards.
  case catalog(MediaItemsFilter, String)
  case watching(WatchingTab)
  case bookmarks
  case bookmarkFolder(Bookmark)
  case history
  case downloads
  case sport
  case collections
  
  func hash(into hasher: inout Hasher) {
    switch self {
    case .content(let id):
      hasher.combine(24); hasher.combine(id)
    case .seasons(let seasons):
      hasher.combine(2); hasher.combine(seasons)
    case .season(let season):
      hasher.combine(3); hasher.combine(season)
    case .player(let item):
      hasher.combine(4); hasher.combine(item.id)
    case .episodePlayer(let episode, _):
      hasher.combine(99); hasher.combine(episode.id)
    case .trailerPlayer(let item):
      hasher.combine(5); hasher.combine(item.id)
    case .filteredCatalog(let filter, let title):
      hasher.combine(6); hasher.combine(filter); hasher.combine(title)
    case .filteredCatalogQuery(let query, let title):
      hasher.combine(13); hasher.combine(query); hasher.combine(title)
    case .genreCatalog(let genreID, let title):
      hasher.combine(23); hasher.combine(genreID); hasher.combine(title)
    case .personSearch(let query, let field, let title):
      hasher.combine(7); hasher.combine(query); hasher.combine(field); hasher.combine(title)
    case .bookmark(let bookmark):
      hasher.combine(9); hasher.combine(bookmark)
    case .collection(let collection):
      hasher.combine(10); hasher.combine(collection)
    case .mediaList(let items, let title):
      hasher.combine(11); hasher.combine(items); hasher.combine(title)
    case .mediaSummaries(let items, let title):
      hasher.combine(14); hasher.combine(items); hasher.combine(title)
    case .castCrew(let people, let title):
      hasher.combine(12); hasher.combine(people); hasher.combine(title)
    case .catalog(let filter, let title):
      hasher.combine(15); hasher.combine(filter); hasher.combine(title)
    case .watching(let tab):
      hasher.combine(16); hasher.combine(tab)
    case .bookmarks:
      hasher.combine(17)
    case .bookmarkFolder(let bookmark):
      hasher.combine(18); hasher.combine(bookmark)
    case .history:
      hasher.combine(19)
    case .downloads:
      hasher.combine(20)
    case .sport:
      hasher.combine(21)
    case .collections:
      hasher.combine(22)
    }
  }
  
  static func == (lhs: Route, rhs: Route) -> Bool {
    lhs.hashValue == rhs.hashValue
  }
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
