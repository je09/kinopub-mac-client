//
//  MediaExtrasLoader.swift
//  KinoPubAppleClient
//
//  Loads Kinopoisk-sourced supplementary content (facts / reviews / full crew / stills) for a
//  media detail page via the kpapp.link kpapi proxy. Best-effort by design: a failure hides its
//  section and never triggers a global error; the whole block settles in one layout change.
//

import Foundation

/// Kinopoisk extras (facts / reviews / crew / stills) for a single title. Independently loadable:
/// owns its own `extrasLoaded` flag so the page can reserve skeleton space and settle once.
@MainActor
final class MediaExtrasLoader: ObservableObject {

  @Published private(set) var facts: [MediaFact] = []
  @Published private(set) var reviews: MediaReviewsSummary = MediaReviewsSummary(items: [])
  @Published private(set) var staff: [CastCrewMember] = []
  @Published private(set) var images: [MediaStill] = []
  /// True when the extras block has settled (loaded, or known-unavailable). The view uses it to
  /// decide whether to keep reserving skeleton space.
  @Published private(set) var extrasLoaded: Bool = false

  private let extrasService: any MediaExtrasProviding
  private let reviewsProvider: any ReviewsProviding
  private var loadTask: Task<Void, Never>?

  init(extrasService: any MediaExtrasProviding, reviewsProvider: any ReviewsProviding = NoopReviewsProvider()) {
    self.extrasService = extrasService
    self.reviewsProvider = reviewsProvider
  }

  deinit {
    loadTask?.cancel()
  }

  /// Loads facts / reviews / crew / stills for this title. Requires a Kinopoisk id; each request
  /// is independent and best-effort (a failure hides its section). A non-positive id marks the
  /// extras loaded (there will never be data) so the page stops reserving skeleton space.
  func load(filmId: Int, anilistID: Int? = nil) {
    loadTask?.cancel()
    extrasLoaded = false
    guard filmId > 0 else {
      // Providers without a Kinopoisk id (Anime365) still get the review shelf from AniList.
      loadReviewsFallback(anilistID: anilistID)
      return
    }
    // Resolve all four together and publish once, so the extras block settles in a single layout
    // change (with the skeleton reserving its space) instead of four staggered pops.
    let service = extrasService
    loadTask = Task { [weak self] in
      async let f = service.facts(filmId: filmId)
      async let r = service.reviews(filmId: filmId)
      async let s = service.staff(filmId: filmId)
      async let i = service.images(filmId: filmId)
      let facts = ((try? await f) ?? []).map(KinoPubExtrasMapping.fact)
      let reviews = KinoPubExtrasMapping.reviews((try? await r) ?? .empty)
      let staff = ((try? await s) ?? []).map(KinoPubExtrasMapping.staffMember)
      let images = ((try? await i) ?? []).map(KinoPubExtrasMapping.still)
      guard !Task.isCancelled else { return }
      self?.facts = facts
      self?.reviews = reviews
      self?.staff = staff
      self?.images = images
      self?.extrasLoaded = true
    }
  }

  /// Best-effort AniList reviews for providers without a Kinopoisk id. Publishes under the same
  /// `extrasLoaded` flag so the block settles once.
  private func loadReviewsFallback(anilistID: Int?) {
    guard let anilistID, anilistID > 0 else {
      extrasLoaded = true
      return
    }
    let provider = reviewsProvider
    loadTask = Task { [weak self] in
      let reviews = await provider.reviews(anilistID: anilistID)
      guard !Task.isCancelled else { return }
      self?.reviews = MediaReviewsSummary(
        items: reviews.map {
          MediaReview(
            id: "anilist-\($0.id)",
            type: $0.score.map { "Score: \($0)/100" },
            date: nil,
            author: $0.author,
            title: $0.summary,
            body: nil)
        })
      self?.extrasLoaded = true
    }
  }
}
