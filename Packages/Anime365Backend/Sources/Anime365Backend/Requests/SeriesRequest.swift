import Foundation

/// `GET /series` — catalog/search list with `afterId` cursor pagination.
public struct SeriesListRequest: Endpoint {
  public let query: String?
  public let chips: String?
  public let afterId: Int?
  public let order: String?
  public let myAnimeListId: Int?
  public let isActive: Bool?
  public let isAiring: Bool?
  public let type: String?
  public let year: Int?
  public let season: String?

  public init(
    query: String? = nil,
    chips: String? = nil,
    afterId: Int? = nil,
    order: String? = nil,
    myAnimeListId: Int? = nil,
    isActive: Bool? = nil,
    isAiring: Bool? = nil,
    type: String? = nil,
    year: Int? = nil,
    season: String? = nil
  ) {
    self.query = query
    self.chips = chips
    self.afterId = afterId
    self.order = order
    self.myAnimeListId = myAnimeListId
    self.isActive = isActive
    self.isAiring = isAiring
    self.type = type
    self.year = year
    self.season = season
  }

  public var path: String { "/series" }

  public var parameters: HTTPParameters? {
    var params: HTTPParameters = [:]
    if let query, !query.isEmpty { params["query"] = query }
    if let chips, !chips.isEmpty { params["chips"] = chips }
    if let afterId { params["afterId"] = afterId }
    if let order, !order.isEmpty { params["order"] = order }
    if let myAnimeListId { params["myAnimeListId"] = myAnimeListId }
    if let isActive { params["isActive"] = isActive }
    if let isAiring { params["isAiring"] = isAiring }
    if let type, !type.isEmpty { params["type"] = type }
    if let year { params["year"] = year }
    if let season, !season.isEmpty { params["season"] = season }
    return params.isEmpty ? nil : params
  }
}

/// `GET /series/{id}` — one series.
public struct SeriesDetailRequest: Endpoint {
  public let id: Int
  public init(id: Int) { self.id = id }
  public var path: String { "/series/\(id)" }
}

/// `GET /catalog/{id}` — the series page on the site root (carries the franchise watch order).
public struct CatalogPageRequest: Endpoint {
  public let seriesID: Int
  public init(seriesID: Int) {
    self.seriesID = seriesID
  }
  public var path: String { "/catalog/\(seriesID)" }
}
