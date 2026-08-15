//
//  MediaExtrasLoader.swift
//  KinoPubAppleClient
//
//  Loads Kinopoisk-sourced supplementary content (facts / reviews / full crew / stills) for a
//  media detail page via the kpapp.link kpapi proxy. Best-effort by design: a failure hides its
//  section and never triggers a global error; the whole block settles in one layout change.
//

import Foundation
import KinoPubBackend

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
  private var loadTask: Task<Void, Never>?

  init(extrasService: any MediaExtrasProviding) {
    self.extrasService = extrasService
  }

  deinit {
    loadTask?.cancel()
  }

  /// Loads facts / reviews / crew / stills for this title. Requires a Kinopoisk id; each request
  /// is independent and best-effort (a failure hides its section).
  func load(for item: MediaItem) {
    loadTask?.cancel()
    extrasLoaded = false
    // No Kinopoisk id → there will never be extras; mark loaded so the view doesn't reserve skeleton
    // space for sections that can't appear.
    guard let filmId = item.kinopoisk, filmId > 0 else {
      extrasLoaded = true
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
      let facts = ((try? await f) ?? []).map(Self.mapFact)
      let reviews = Self.mapReviews((try? await r) ?? .empty)
      let staff = ((try? await s) ?? []).map(Self.mapStaffMember)
      let images = ((try? await i) ?? []).map(Self.mapStill)
      guard !Task.isCancelled else { return }
      self?.facts = facts
      self?.reviews = reviews
      self?.staff = staff
      self?.images = images
      self?.extrasLoaded = true
    }
  }

  /// Maps a transport fact into the render-only presentation value.
  nonisolated private static func mapFact(_ fact: KpFact) -> MediaFact {
    MediaFact(id: fact.text, text: fact.text, isBlooper: fact.isBlooper)
  }

  /// Maps a transport review page into the render-only presentation value.
  nonisolated private static func mapReviews(_ page: KpReviewsPage) -> MediaReviewsSummary {
    MediaReviewsSummary(items: page.items.map(mapReview))
  }

  nonisolated private static func mapReview(_ review: KpReview) -> MediaReview {
    let identity = [
      review.kinopoiskId.map(String.init) ?? "",
      review.author ?? "",
      review.title ?? "",
      review.date ?? ""
    ].joined(separator: "|")
    return MediaReview(
      id: identity,
      type: review.type,
      date: review.date,
      author: review.author,
      title: review.title,
      body: review.description)
  }

  /// Maps a transport still into the render-only presentation value.
  nonisolated private static func mapStill(_ image: KpImage) -> MediaStill {
    let id = image.previewUrl ?? image.imageUrl ?? UUID().uuidString
    return MediaStill(id: id, imageUrl: image.imageUrl, previewUrl: image.previewUrl)
  }

  /// Maps a transport crew member into the render-only presentation value.
  nonisolated private static func mapStaffMember(_ member: KpStaffMember) -> CastCrewMember {
    CastCrewMember(
      id: member.staffId,
      displayName: member.displayName,
      professionKey: member.professionKey ?? "",
      professionText: member.professionText,
      posterUrl: member.posterUrl,
      role: member.description?.trimmingCharacters(in: .whitespacesAndNewlines))
  }
}
