import Foundation

/// `GET /translations` — fan translations for a series.
public struct TranslationsListRequest: Endpoint {
  public let seriesId: Int?
  public init(seriesId: Int? = nil) { self.seriesId = seriesId }
  public var path: String { "/translations" }
  public var parameters: HTTPParameters? {
    seriesId.map { ["seriesId": $0] }
  }
}

/// `GET /translations/{id}` — one translation.
public struct TranslationDetailRequest: Endpoint {
  public let id: Int
  public init(id: Int) { self.id = id }
  public var path: String { "/translations/\(id)" }
}

/// `GET /translations/embed/{id}` — playback/embed data for a translation.
public struct TranslationEmbedRequest: Endpoint {
  public let id: Int
  public init(id: Int) { self.id = id }
  public var path: String { "/translations/embed/\(id)" }
}
