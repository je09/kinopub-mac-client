//
//  MergedHomeFeedRepository.swift
//  KinoPubAppleClient
//
//  Home feed, provider-merged: the kino.pub fresh shelves keep their own items and the Anime365
//  catalog contributes the current-year releases to the same "New Movies" / "New Series" shelves.
//  Only "worthwhile" titles make the shelves — the best available rating (IMDb / Kinopoisk / MAL)
//  must clear the floor — sorted best-first, so the home really shows current AND interesting
//  content. The anime365 fetch is best-effort: a failure leaves the kino.pub shelves untouched.
//

import Foundation
import Anime365Data
import KinoPubDomain

nonisolated struct MergedHomeFeedRepository: HomeFeedRepository {
  /// A title is worth the home shelf when any of its public scores clears the floor
  /// ("8 и выше — стоящее").
  private static let ratingFloor: Double = 8.0

  private let kino: any HomeFeedRepository
  private let anime365: Anime365CatalogAdapter?
  private let calendar: Calendar

  init(
    kino: any HomeFeedRepository,
    anime365: Anime365CatalogAdapter?,
    calendar: Calendar = .current
  ) {
    self.kino = kino
    self.anime365 = anime365
    self.calendar = calendar
  }

  func home(forceRefresh: Bool) async throws -> HomeFeed {
    let feed = try await kino.home(forceRefresh: forceRefresh)
    guard let anime365 else { return feed }
    let year = String(calendar.component(.year, from: Date()))
    let current = (try? await anime365.mediaSummaries(
      query: MediaQuery(year: year, limit: 200),
      forceRefresh: forceRefresh))?.items ?? []
    let movies = current.filter { $0.type == "movie" }
    let serials = current.filter { $0.type != "movie" }
    return HomeFeed(
      shelves: feed.shelves.map { shelf in
        let extras = shelf.category == .movie ? movies : serials
        // Six worthwhile titles per provider, combined and sorted by the best rating — the home
        // shelf stays current (this year), interesting (8+) and balanced across providers.
        let kinoItems = Array(Self.worthwhile(shelf.items).prefix(6))
        let animeItems = Array(Self.worthwhile(extras).prefix(6))
        let items = Self.worthwhile(kinoItems + animeItems)
        return HomeShelf(
          id: shelf.id,
          title: shelf.title,
          items: items,
          ranked: shelf.ranked,
          category: shelf.category)
      },
      hero: feed.hero)
  }

  /// "Worthwhile" = the best public score clears the floor; ordered best-first.
  static func worthwhile(_ items: [MediaSummary]) -> [MediaSummary] {
    items
      .filter { Self.bestRating(of: $0) >= ratingFloor }
      .sorted { Self.bestRating(of: $0) > Self.bestRating(of: $1) }
  }

  private static func bestRating(of item: MediaSummary) -> Double {
    max(
      item.imdbRating ?? 0,
      item.kinopoiskRating ?? 0,
      item.malRating ?? 0)
  }
}
