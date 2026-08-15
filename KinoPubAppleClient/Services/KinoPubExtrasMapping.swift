//
//  KinoPubExtrasMapping.swift
//  KinoPubAppleClient
//
//  Maps the transport Kinopoisk extras (facts / reviews / crew / stills) into the render-only
//  display values the media-detail extras views consume. Lives in Services so the loader and views
//  never import provider transport types.
//

import Foundation
import KinoPubBackend

nonisolated enum KinoPubExtrasMapping {
  static func fact(_ fact: KpFact) -> MediaFact {
    MediaFact(id: fact.text, text: fact.text, isBlooper: fact.isBlooper)
  }

  static func reviews(_ page: KpReviewsPage) -> MediaReviewsSummary {
    MediaReviewsSummary(items: page.items.map(review))
  }

  static func review(_ review: KpReview) -> MediaReview {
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

  static func still(_ image: KpImage) -> MediaStill {
    let id = image.previewUrl ?? image.imageUrl ?? UUID().uuidString
    return MediaStill(id: id, imageUrl: image.imageUrl, previewUrl: image.previewUrl)
  }

  static func staffMember(_ member: KpStaffMember) -> CastCrewMember {
    CastCrewMember(
      id: member.staffId,
      displayName: member.displayName,
      professionKey: member.professionKey ?? "",
      professionText: member.professionText,
      posterUrl: member.posterUrl,
      role: member.description?.trimmingCharacters(in: .whitespacesAndNewlines))
  }
}
