//
//  KinopoiskExtrasAdapter.swift
//  KinoPubAppleClient
//
//  Kinopoisk extras capability for the media detail page. Owns the DTO-to-display mapping, so the
//  MediaExtrasProviding contract and its consumers never see KinoPubBackend transport types.
//

import Foundation
import KinoPubBackend

/// Wraps the kpapi proxy and maps its payloads into the neutral extra types.
nonisolated struct KinopoiskExtrasAdapter: MediaExtrasProviding {
  private let service: KinopoiskExtrasService

  init(service: KinopoiskExtrasService) {
    self.service = service
  }

  func facts(filmId: Int) async throws -> [MediaFact] {
    try await service.facts(filmId: filmId).map(Self.fact)
  }

  func reviews(filmId: Int) async throws -> MediaReviewsSummary {
    MediaReviewsSummary(items: try await service.reviews(filmId: filmId).items.map(Self.review))
  }

  func staff(filmId: Int) async throws -> [CastCrewMember] {
    try await service.staff(filmId: filmId).map(Self.staffMember)
  }

  func images(filmId: Int) async throws -> [MediaStill] {
    try await service.images(filmId: filmId).map(Self.still)
  }

  private static func fact(_ fact: KpFact) -> MediaFact {
    MediaFact(id: fact.text, text: fact.text, isBlooper: fact.isBlooper)
  }

  private static func review(_ review: KpReview) -> MediaReview {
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

  private static func still(_ image: KpImage) -> MediaStill {
    let id = image.previewUrl ?? image.imageUrl ?? UUID().uuidString
    return MediaStill(id: id, imageUrl: image.imageUrl, previewUrl: image.previewUrl)
  }

  private static func staffMember(_ member: KpStaffMember) -> CastCrewMember {
    CastCrewMember(
      id: member.staffId,
      displayName: member.displayName,
      professionKey: member.professionKey ?? "",
      professionText: member.professionText,
      posterUrl: member.posterUrl,
      role: member.description?.trimmingCharacters(in: .whitespacesAndNewlines))
  }
}