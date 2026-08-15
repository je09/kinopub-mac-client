//
//  KinoPubFilterMapping.swift
//  KinoPubAppleClient
//
//  Bridges the filter modal's `MediaItemsFilter` (kino.pub-flavoured, transport-typed) to the
//  provider-neutral `MediaQuery` the catalog consumes. Lives in Services so Presentation never
//  touches transport types; the sheet converts at its boundary.
//

import KinoPubBackend
import KinoPubDomain

nonisolated enum KinoPubFilterMapping {
  /// Domain projection of the modal's filter state.
  static func query(from filter: MediaItemsFilter) -> MediaQuery {
    MediaQuery(
      kind: filter.contentType.kind,
      genre: filter.genres.first.map(String.init),
      country: filter.countries.first.map(String.init),
      year: filter.year,
      period: filter.period,
      sort: filter.sort,
      imdbMin: filter.imdbMin,
      kinopoiskMin: filter.kinopoiskMin,
      qualityMin: qualityMin(filter),
      qualityMax: filter.withoutHD ? 720 : nil,
      requiresAC3: filter.wantAC3 ? true : nil)
  }

  /// Modal-filter state seeded from a domain query (opening Filters on a pre-filtered catalog).
  static func filter(from query: MediaQuery, contentType: MediaType) -> MediaItemsFilter {
    var filter = MediaItemsFilter(
      contentType: contentType,
      genres: query.genre.flatMap(Int.init).map { [$0] } ?? [],
      countries: query.country.flatMap(Int.init).map { [$0] } ?? [],
      year: query.year,
      age: nil,
      sort: query.sort)
    filter.period = query.period
    filter.imdbMin = query.imdbMin
    filter.kinopoiskMin = query.kinopoiskMin
    filter.wantHD = (query.qualityMin ?? 0) >= 720 && (query.qualityMin ?? 0) < 2160
    filter.want4K = (query.qualityMin ?? 0) >= 2160
    filter.withoutHD = (query.qualityMax ?? 0) <= 720 && query.qualityMax != nil
    filter.wantAC3 = query.requiresAC3 == true
    return filter
  }

  static func mediaType(from kind: MediaKind?) -> MediaType {
    switch kind {
    case .movie: return .movie
    case .serial: return .serial
    case .threeD: return .threeD
    case .concert: return .concert
    case .documovie: return .documovie
    case .docuserial: return .docuserial
    case .tvshow: return .tvshow
    case .none, .unknown: return .movie
    }
  }

  private static func qualityMin(_ filter: MediaItemsFilter) -> Int? {
    let min4K = filter.want4K ? 2160 : 0
    let minHD = filter.wantHD ? 720 : 0
    let value = max(min4K, minHD)
    return value > 0 ? value : nil
  }
}

nonisolated extension MediaType {
  var kind: MediaKind? {
    switch self {
    case .movie: return .movie
    case .serial: return .serial
    case .threeD: return .threeD
    case .concert: return .concert
    case .documovie: return .documovie
    case .docuserial: return .docuserial
    case .tvshow: return .tvshow
    }
  }
}


// MARK: - MediaItemsFilter (legacy kino.pub filter value)

/// Lightweight value describing the active catalog filter consumed by the detail-page routes and
/// the filter modal. Superseded by `MediaQuery` for catalog data access; retained for route payloads
/// that still carry presets (genre/country/year facets, section presets).
nonisolated struct MediaItemsFilter: Equatable, Hashable, Sendable {
  var contentType: MediaType
  /// Raw `type` override for presets that span several types (e.g. Anime = "movie,serial").
  var rawType: String?
  var genres: [Int]
  var countries: [Int]
  var year: String?
  var age: String?
  var sort: String?
  /// Filter by a director / actor name (used by the "More from … / More with …" detail shelves).
  var director: String?
  var cast: String?

  // Extended web-filter parameters. All optional so existing call sites keep working.
  var subtitles: String?
  /// Minimum Kinopoisk rating (0...10, 0.1 steps), when set.
  var kinopoiskMin: Double?
  /// Minimum IMDb rating (0...10, 0.1 steps), when set.
  var imdbMin: Double?
  var period: String?
  var language: String?
  var translation: String?
  var wantHD: Bool = false
  var withoutHD: Bool = false
  var want4K: Bool = false
  var wantAC3: Bool = false

  func replacingContentType(with contentType: MediaType) -> Self {
    var copy = self
    copy.contentType = contentType
    copy.rawType = nil
    return copy
  }

  /// Number of active filter facets (drives the toolbar badge). Excludes sort/type.
  var activeCount: Int {
    var count = 0
    if !genres.isEmpty { count += 1 }
    if !countries.isEmpty { count += 1 }
    if year != nil { count += 1 }
    if age != nil { count += 1 }
    if subtitles != nil { count += 1 }
    if language != nil { count += 1 }
    if translation != nil { count += 1 }
    if (kinopoiskMin ?? 0) > 0 { count += 1 }
    if (imdbMin ?? 0) > 0 { count += 1 }
    if period != nil { count += 1 }
    if wantHD { count += 1 }
    if withoutHD { count += 1 }
    if want4K { count += 1 }
    if wantAC3 { count += 1 }
    return count
  }


  // MARK: - Best-effort backend param mappings (see FilterItemsRequest for caveats)

  var imdbParam: String? {
    guard let imdbMin, imdbMin > 0 else { return nil }
    return String(format: "%g", imdbMin)
  }

  var kinopoiskParam: String? {
    guard let kinopoiskMin, kinopoiskMin > 0 else { return nil }
    return String(format: "%g", kinopoiskMin)
  }

  /// HD / 4K quality identifiers (best-effort).
  var qualityParams: [String]? {
    var values: [String] = []
    if wantHD { values.append("hd") }
    if want4K { values.append("4k") }
    return values.isEmpty ? nil : values
  }

  /// HD-exclusion / AC3 conditions (best-effort).
  var conditionParams: [String]? {
    var values: [String] = []
    if withoutHD { values.append("without_hd") }
    if wantAC3 { values.append("ac3") }
    return values.isEmpty ? nil : values
  }
}
