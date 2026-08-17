//
//  SecondaryHomeFeedProviding.swift
//  KinoPubAppleClient
//
//  What a non-primary provider contributes to the merged home shelves. Merged repositories depend
//  on this capability, never on a concrete provider adapter (ADR-0002 §5).
//

import Foundation
import KinoPubDomain

protocol SecondaryHomeFeedProviding: Sendable {
  /// Current-year items of every kind (movies + serials) for the home "New" shelves.
  func currentYearReleases(year: Int, limit: Int, forceRefresh: Bool) async throws -> [MediaSummary]
}