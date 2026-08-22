//
//  KinoPubFilterMapping.swift
//  KinoPubAppleClient
//
//  Provider-kind ↔ transport-type mapping for the catalog/filter boundary. Lives in Services so
//  Presentation never touches transport types.
//

import KinoPubBackend
import KinoPubDomain

nonisolated enum KinoPubFilterMapping {
  static func mediaType(from kind: MediaKind?) -> MediaType {
    switch kind {
    case .movie: return .movie
    case .serial: return .serial
    case .threeD: return .threeD
    case .concert: return .concert
    case .documovie: return .documovie
    case .docuserial: return .docuserial
    case .tvshow: return .tvshow
    case .anime: return .serial
    case .none, .unknown: return .movie
    }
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
