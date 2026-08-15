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
