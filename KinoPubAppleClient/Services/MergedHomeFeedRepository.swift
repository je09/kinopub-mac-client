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
import KinoPubDomain

nonisolated struct MergedHomeFeedRepository: HomeFeedRepository {
  /// A title is worth the home shelf when any of its public scores clears the floor
  /// ("8 и выше — стоящее").
  private static let ratingFloor: Double = 8.0

  private let kino: any HomeFeedRepository
  private let anime365: (any SecondaryHomeFeedProviding)?
  /// Signed-out secondary providers contribute nothing; checked per call because the user connects
  /// and disconnects Anime365 from Settings while the app runs.
  private let isAnime365Authorized: @Sendable () async -> Bool
  private let calendar: Calendar

  init(
    kino: any HomeFeedRepository,
    anime365: (any SecondaryHomeFeedProviding)?,
    isAnime365Authorized: @escaping @Sendable () async -> Bool = { true },
    calendar: Calendar = .current
  ) {
    self.kino = kino
    self.anime365 = anime365
    self.isAnime365Authorized = isAnime365Authorized
    self.calendar = calendar
  }

  func home(forceRefresh: Bool) async throws -> HomeFeed {
    let feed = try await kino.home(forceRefresh: forceRefresh)
    guard let anime365, await isAnime365Authorized() else { return feed }
    let year = calendar.component(.year, from: Date())
    let current =
      (try? await anime365.currentYearReleases(year: year, limit: 200, forceRefresh: forceRefresh))
      ?? []
    let movies = current.filter { $0.type == "movie" }
    let serials = current.filter { $0.type != "movie" }
    return HomeFeed(
      shelves: feed.shelves.map { shelf in
        let extras = shelf.category == .movie ? movies : serials
        let items: [MediaSummary]
        if extras.isEmpty {
          // One provider: twelve titles.
          items = Self.shelfItems(shelf.items, limit: 12)
        } else {
          // Two providers: six each (the 8+ premium first, then fill).
          items = Self.shelfItems(
            Self.shelfItems(shelf.items, limit: 6) + Self.shelfItems(extras, limit: 6),
            limit: 12)
        }
        return HomeShelf(
          id: shelf.id,
          title: shelf.title,
          items: items,
          ranked: shelf.ranked,
          category: shelf.category)
      },
      hero: feed.hero)
  }

  /// Shelf items: the premium (best rating >= 8) lead, then the rest fill up to `limit` —
  /// rating-sorted, so the shelf is always full and the worthwhile titles are first.
  static func shelfItems(_ items: [MediaSummary], limit: Int) -> [MediaSummary] {
    let sorted = items.sorted { Self.bestRating(of: $0) > Self.bestRating(of: $1) }
    let premium = sorted.filter { Self.bestRating(of: $0) >= ratingFloor }
    let rest = sorted.filter { Self.bestRating(of: $0) < ratingFloor }
    return Array((premium + rest).prefix(limit))
  }

  private static func bestRating(of item: MediaSummary) -> Double {
    max(
      item.imdbRating ?? 0,
      item.kinopoiskRating ?? 0,
      item.malRating ?? 0)
  }
}
