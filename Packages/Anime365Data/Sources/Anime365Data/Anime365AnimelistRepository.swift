import Foundation
import Anime365Backend
import KinoPubDomain

/// Reads/writes the site animelist status (a watched-state analog) through the site's HTML form
/// (`/animelist/edit/{id}`), which requires the session cookie established by `/api/login`.
public struct Anime365AnimelistRepository {
  private let siteClient: any HTTPClient

  public init(siteClient: any HTTPClient) {
    self.siteClient = siteClient
  }

  /// Sets a series' animelist status (or removes it when `status` is nil).
  public func setStatus(seriesID: Int, status: Anime365AnimelistStatus?) async throws {
    // Any site page carries the global csrf token; the animelist edit form needs it plus the
    // session cookie (both live in the site client's cookie store).
    let page = try await siteClient.performRawRequest(with: SitePageRequest())
    guard let csrf = CSRFPageParser.csrfToken(from: String(decoding: page, as: UTF8.self)) else {
      throw MediaError.transport(.unknown)
    }
    _ = try await siteClient.performRawRequest(with: AnimelistEditRequest(
      csrf: csrf,
      seriesID: seriesID,
      status: status))
  }
}

/// `GET /` — any site page; carries the global csrf token in its markup.
public struct SitePageRequest: Endpoint {
  public init() {}
  public var path: String { "/" }
}

/// `POST /animelist/edit/{id}` — sets the series' animelist status (form body + csrf).
public struct AnimelistEditRequest: Endpoint {
  public let csrf: String
  public let seriesID: Int
  public let status: Anime365AnimelistStatus?

  public init(csrf: String, seriesID: Int, status: Anime365AnimelistStatus?) {
    self.csrf = csrf
    self.seriesID = seriesID
    self.status = status
  }

  public var path: String { "/animelist/edit/\(seriesID)" }
  public var method: HTTPMethod { .post }
  public var bodyParameters: HTTPParameters? {
    var params: HTTPParameters = ["csrf": csrf]
    if let status {
      params["status"] = status.rawValue
    } else {
      params["status"] = -1
    }
    return params
  }
}
