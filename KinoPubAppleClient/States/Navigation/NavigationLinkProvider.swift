//
//  NavigationLinkProvider.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 31.07.2023.
//

import Foundation
import SwiftUI
import KinoPubBackend
import KinoPubDomain
import KinoPubUI

protocol NavigationLinkProvider {
  func link(for item: MediaItem) -> any Hashable
  func player(for item: any PlayableItem) -> any Hashable
  func episodePlayer(for episode: Episode, queue: [Episode]) -> any Hashable
  func trailerPlayer(for item: any PlayableItem) -> any Hashable
  func seasons(for seasons: [Season]) -> any Hashable
  func season(for season: Season) -> any Hashable
  /// A filtered catalog (genre/country/year/etc.) opened from a detail page.
  func filteredCatalog(filter: MediaItemsFilter, title: String) -> (any Hashable)?
  /// A person search (actor/director) opened from a detail page.
  func personSearch(query: String, field: String, title: String) -> (any Hashable)?
}

/// The one and only link provider: every section now navigates with the shared `Route` type.
struct RouteLinkProvider: NavigationLinkProvider {
  func link(for item: MediaItem) -> any Hashable { Route.details(item) }
  func player(for item: any PlayableItem) -> any Hashable { Route.player(item) }
  func episodePlayer(for episode: Episode, queue: [Episode]) -> any Hashable {
    Route.episodePlayer(episode, queue)
  }
  func trailerPlayer(for item: any PlayableItem) -> any Hashable { Route.trailerPlayer(item) }
  func seasons(for seasons: [Season]) -> any Hashable { Route.seasons(seasons) }
  func season(for season: Season) -> any Hashable { Route.season(season) }
  func filteredCatalog(filter: MediaItemsFilter, title: String) -> (any Hashable)? {
    Route.filteredCatalog(filter, title)
  }
  func personSearch(query: String, field: String, title: String) -> (any Hashable)? {
    Route.personSearch(query, field, title)
  }
}

// MARK: - Shared destination resolver

extension View {
  /// Registers the shared `Route` destinations on a `NavigationStack`. Every section uses this,
  /// so all detail stacks share one path element type (see `Route`).
  func routeDestinations() -> some View {
    navigationDestination(for: Route.self) { route in
      RouteDestinationView(route: route)
    }
  }
}

/// Builds the destination view for any `Route`. Each destination constructs its own models from
/// the app context, so this is section-agnostic and can be reused everywhere.
struct RouteDestinationView: View {
  let route: Route
  
  @Environment(\.featureFactories) private var injectedFeatures
  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }
  
  var body: some View {
    switch route {
    case .details(let item):
      mediaItem(id: item.id)
    case .content(let id):
      providerMediaItem(id: id)
    case .detailsByID(let id):
      mediaItem(id: id)
    case .seasons(let seasons):
      SeasonsView(model: SeasonsModel(seasons: seasons, linkProvider: RouteLinkProvider()))
    case .season(let season):
      SeasonView(model: features.media.makeSeasonModel(season))
    case .player(let item):
      player(item, mode: .media)
    case .episodePlayer(let episode, let queue):
      player(episode, mode: .media, episodeQueue: queue)
    case .trailerPlayer(let item):
      player(item, mode: .trailer)
    case .filteredCatalog(let filter, let title):
      FilteredCatalogView(
        catalog: features.browse.makeCatalog(filter: filter),
        title: title,
        linkProvider: RouteLinkProvider())
    case .filteredCatalogQuery(let query, let title):
      FilteredCatalogView(
        catalog: features.browse.makeCatalog(filter: MediaItemsFilter(query: query)),
        title: title,
        linkProvider: RouteLinkProvider())
    case .genreCatalog(let genreID, let title):
      FilteredCatalogView(
        catalog: features.browse.makeCatalog(
          filter: MediaItemsFilter(contentType: .movie, genres: [genreID], countries: [])),
        title: title,
        linkProvider: RouteLinkProvider(),
        genreID: genreID)
    case .personSearch(let query, let field, let title):
      PersonSearchView(
        model: features.browse.makeSearchModel(),
        query: query,
        field: field,
        title: title,
        linkProvider: RouteLinkProvider())
    case .bookmark(let bookmark):
      BookmarkView(model: features.library.makeBookmarkModel(bookmark))
    case .collection(let collection):
      CollectionDetailView(model: features.browse.makeCollectionDetailModel(collection))
    case .mediaList(let items, let title):
      MediaListGridView(items: items, title: title)
    case .mediaSummaries(let items, let title):
      SearchMediaGridView(items: items, title: title)
    case .castCrew(let people, let title):
      SearchCastCrewView(people: people, title: title)
    case .catalog(let filter, let title):
      FilteredCatalogView(
        catalog: features.browse.makeCatalog(filter: filter),
        title: title,
        linkProvider: RouteLinkProvider())
    case .watching(let tab):
      WatchingView(model: features.browse.makeWatchingModel(tab: tab))
        .environment(\.sectionEmbedded, true)
        .routeDestinations()
    case .bookmarks:
      BookmarksView(catalog: features.library.makeBookmarksCatalog())
        .environment(\.sectionEmbedded, true)
        .routeDestinations()
    case .bookmarkFolder(let bookmark):
      BookmarkView(model: features.library.makeBookmarkModel(bookmark))
    case .history:
      HistoryView(catalog: features.library.makeHistoryModel())
        .environment(\.sectionEmbedded, true)
        .routeDestinations()
    case .downloads:
      DownloadsView(catalog: features.downloads.makeCatalog())
        .environment(\.sectionEmbedded, true)
        .routeDestinations()
    case .sport:
      SportView(model: features.browse.makeSportModel())
        .environment(\.sectionEmbedded, true)
        .routeDestinations()
    case .collections:
      CollectionsView(model: features.browse.makeCollectionsModel())
        .environment(\.sectionEmbedded, true)
        .routeDestinations()
    }
  }
  
  @ViewBuilder
  private func providerMediaItem(id: ContentID) -> some View {
    switch features.media.makeMediaDetailRoute(for: id) {
    case .legacy(let model):
      MediaItemView(model: model)
    case .unavailable(let contentID):
      ProviderUnavailableView(providerID: contentID.provider)
    }
  }

  @ViewBuilder
  private func mediaItem(id: Int) -> some View {
    MediaItemView(model: features.media.makeMediaItemModel(id: id))
  }
  
  @ViewBuilder
  private func player(
    _ item: any PlayableItem,
    mode: WatchMode,
    episodeQueue: [Episode] = []
  ) -> some View {
    PlayerView(
      manager: features.media.makePlayerManager(
        item: item,
        mode: mode,
        episodeQueue: episodeQueue))
  }
}

// MARK: - Domain query mapping

extension MediaItemsFilter {
  /// Maps a domain browse query to the transport filter. Search's browse cards only target the
  /// movie catalog today, so `.all` falls back to `.movie` (a full catalog would need a filter
  /// without a content type, which the transport envelope can't express).
  init(query: CatalogQuery) {
    let contentType: MediaType
    switch query.kind {
    case .all, .movie: contentType = .movie
    case .serial: contentType = .serial
    }
    self.init(
      contentType: contentType,
      genres: query.genreID.map { [$0] } ?? [],
      countries: [],
      year: nil,
      age: nil,
      sort: query.sort?.rawValue)
  }
}
