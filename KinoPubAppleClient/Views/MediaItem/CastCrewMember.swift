//
//  CastCrewMember.swift
//  KinoPubAppleClient
//
//  Render-only crew member for the Cast & Crew shelf/modal. `MediaExtrasLoader` maps the transport
//  Kinopoisk crew into these display values, so the cast/crew views stay provider-type-free.
//

import Foundation

struct CastCrewMember: Identifiable, Hashable {
  let id: Int
  let displayName: String
  let professionKey: String
  let professionText: String?
  let posterUrl: String?
  /// The character played (actors).
  let role: String?
}
