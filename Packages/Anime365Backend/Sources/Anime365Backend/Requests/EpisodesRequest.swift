import Foundation

/// `GET /episodes` — episodes for a series (optionally filtered by episode number/type).
public struct EpisodesListRequest: Endpoint {
  public let seriesId: Int?
  public let episodeInt: Double?
  public let episodeType: String?
  public let isActive: Bool?
  public let isFirstUploaded: Bool?

  public init(
    seriesId: Int? = nil,
    episodeInt: Double? = nil,
    episodeType: String? = nil,
    isActive: Bool? = nil,
    isFirstUploaded: Bool? = nil
  ) {
    self.seriesId = seriesId
    self.episodeInt = episodeInt
    self.episodeType = episodeType
    self.isActive = isActive
    self.isFirstUploaded = isFirstUploaded
  }

  public var path: String { "/episodes" }

  public var parameters: HTTPParameters? {
    var params: HTTPParameters = [:]
    if let seriesId { params["seriesId"] = seriesId }
    if let episodeInt { params["episodeInt"] = episodeInt }
    if let episodeType, !episodeType.isEmpty { params["episodeType"] = episodeType }
    if let isActive { params["isActive"] = isActive }
    if let isFirstUploaded { params["isFirstUploaded"] = isFirstUploaded }
    return params.isEmpty ? nil : params
  }
}

/// `GET /episodes/{id}` — one episode.
public struct EpisodeDetailRequest: Endpoint {
  public let id: Int
  public init(id: Int) { self.id = id }
  public var path: String { "/episodes/\(id)" }
}

/// `GET /videos/{id}` — video renditions for an episode.
public struct VideoDetailRequest: Endpoint {
  public let id: Int
  public init(id: Int) { self.id = id }
  public var path: String { "/videos/\(id)" }
}
