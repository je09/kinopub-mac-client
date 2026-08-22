//
//  MediaMetadataDisplay.swift
//  KinoPubAppleClient
//
//  DTO-free display value for the metadata section. The section renders plain values and either a
//  navigation route or a precomputed facet action; provider/DTO knowledge stays in the model.
//

import Foundation
import KinoPubDomain

struct MediaMetadataDisplay {
  struct Facet: Identifiable {
    let id: Int
    let title: String
    /// Non-sidebar destination (pushed as a NavigationLink inside the section's stack).
    let route: (any Hashable)?
    /// Sidebar deep-link action (selects a Library category with a pending filter).
    let action: (() -> Void)?
  }

  struct Ratings {
    let kinopubScore: Double?
    let kinopubVotes: Int
    let imdbScore: Double?
    let imdbVotes: Int?
    let kinopoiskScore: Double?
    let kinopoiskVotes: Int?
    let malScore: Double?
  }

  let year: Int?
  let yearFacet: Facet?
  let countries: [Facet]
  let directors: [Facet]
  let ratings: Ratings
  let isSeries: Bool
  let status: String?
  let totalText: String?
  let durationText: String
  let voice: String?
}

extension MediaMetadataDisplay {
  /// Builds the display from the provider-neutral details. Facets resolve to either a navigation
  /// route (non-sidebar) or a deep-link action (sidebar) via the supplied closures.
  static func make(
    details: MediaDetails,
    usesSidebar: Bool,
    openSection: @escaping (MediaQuery) -> Void,
    countryRoute: @escaping (MediaFacet) -> (any Hashable)?,
    yearRoute: @escaping (Int) -> (any Hashable)?,
    directorRoute: @escaping (String) -> (any Hashable)?,
    directorNames: [String]
  ) -> MediaMetadataDisplay {
    func facet(
      id: Int,
      title: String,
      query: MediaQuery?,
      route: (any Hashable)?
    ) -> Facet? {
      let action: (() -> Void)? = usesSidebar
        ? query.map { q in { openSection(q) } }
        : nil
      return Facet(
        id: id,
        title: title,
        route: usesSidebar ? nil : route,
        action: action)
    }

    let metadata = details.metadata
    let year = metadata.year.flatMap { $0 > 0 ? $0 : nil }
    let yearFacet = year.flatMap {
      facet(
        id: $0,
        title: "\($0)",
        query: MediaQuery(kind: details.kind, year: "\($0)"),
        route: yearRoute($0))
    }
    let countries = metadata.countryFacets.enumerated().compactMap { index, country in
      facet(
        id: index,
        title: country.title,
        query: MediaQuery(kind: details.kind, country: String(country.id)),
        route: countryRoute(country))
    }
    let directors = directorNames.enumerated().compactMap { index, name in
      facet(id: index, title: name, query: nil, route: directorRoute(name))
    }

    let isSeries = details.kind.isSeries
    let totalText: String? = isSeries && !details.seasons.isEmpty
      ? "\(details.seasons.count) \("seasons".localized), \(details.seasons.reduce(0) { $0 + $1.episodes.count }) \("episodes".localized)"
      : nil

    return MediaMetadataDisplay(
      year: year,
      yearFacet: yearFacet,
      countries: countries,
      directors: directors,
      ratings: Ratings(
        kinopubScore: metadata.kinopubRating,
        kinopubVotes: metadata.ratingVotes ?? 0,
        imdbScore: metadata.imdbRating,
        imdbVotes: metadata.imdbVotes,
        kinopoiskScore: metadata.kinopoiskRating,
        kinopoiskVotes: metadata.kinopoiskVotes,
        malScore: metadata.malRating),
      isSeries: isSeries,
      status: isSeries ? ((metadata.finished ?? false) ? "Finished".localized : "Ongoing".localized) : nil,
      totalText: totalText,
      durationText: Self.durationText(
        average: metadata.averageDurationSeconds ?? 0,
        total: metadata.durationSeconds ?? 0),
      voice: metadata.voice?.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  /// People names parsed from a comma-separated field (cast/director), trimmed and non-empty.
  static func names(from field: String?) -> [String] {
    (field ?? "")
      .split(separator: ",")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  private static func durationText(average: Double, total: Double) -> String {
    var parts: [String] = []
    if average > 0 {
      let minutes = Int(average / 60)
      let clock = Self.clock(average)
      parts.append("≈ \(clock) (\(minutes) \("min".localized))")
    }
    if total > 0 {
      parts.append("\("total".localized): \(Self.abbreviated(total))")
    }
    return parts.joined(separator: ", ")
  }

  private static func clock(_ seconds: Double) -> String {
    Swift.Duration.seconds(seconds).formatted(
      .time(pattern: .hourMinuteSecond(padHourToLength: 2)))
  }

  private static func abbreviated(_ seconds: Double) -> String {
    Swift.Duration.seconds(seconds).formatted(
      .units(allowed: [.days, .hours, .minutes], width: .abbreviated))
  }
}
