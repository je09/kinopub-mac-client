import Foundation
import Anime365Backend
import KinoPubDomain

/// Reads/writes the site animelist status (a watched-state analog) through the site's HTML form
/// (`/animelist/edit/{id}`), which requires the session cookie established by `/api/login`.
public struct Anime365AnimelistRepository: Sendable {
  private let siteClient: any HTTPClient

  public init(siteClient: any HTTPClient) {
    self.siteClient = siteClient
  }

  /// Reads the user's animelist rows (status + episode counts) from the site page. The API has no
  /// status endpoint (verified: /api/series ignores status params); the site renders the list
  /// server-side for the authenticated session that `/api/login` established.
  public func fetchRows() async throws -> [Int: AnimelistRow] {
    let page = try await siteClient.performRawRequest(with: AnimelistPageRequest())
    return Self.parseRows(from: String(decoding: page, as: UTF8.self))
  }

  /// Reads the user's animelist statuses from the site page (series id → status).
  public func fetchStatuses() async throws -> [Int: Anime365AnimelistStatus] {
    let page = try await siteClient.performRawRequest(with: AnimelistPageRequest())
    return Self.parseStatuses(from: String(decoding: page, as: UTF8.self))
  }

  /// Per-series animelist row: the status plus the watched/total episode counts ("N / total").
  public struct AnimelistRow: Equatable, Sendable {
    public let status: Anime365AnimelistStatus
    public let watchedEpisodes: Int?
    public let totalEpisodes: Int?
  }

  /// Parses the animelist page: each `m-animelist-card` carries the status code
  /// (`data-status="0..4"`) and contains the series rows (`data-id` + an "N / total" cell).
  static func parseStatuses(from html: String) -> [Int: Anime365AnimelistStatus] {
    parseRows(from: html).mapValues(\.status)
  }

  /// Parses the animelist rows with their status and episode counts.
  static func parseRows(from html: String) -> [Int: AnimelistRow] {
    var result: [Int: AnimelistRow] = [:]
    let cards = html.components(separatedBy: "m-animelist-card")
    for card in cards.dropFirst() {
      guard let code = Self.statusCode(in: card),
            let status = Anime365AnimelistStatus(rawValue: code)
      else { continue }
      for id in Self.seriesIDs(in: card) {
        let counts = Self.episodeCounts(in: card, forSeriesID: id)
        result[id] = AnimelistRow(
          status: status,
          watchedEpisodes: counts.watched,
          totalEpisodes: counts.total)
      }
    }
    return result
  }

  /// The "N / total" cell of a specific row (both numbers are integers in the cell markup).
  private static func episodeCounts(in card: String, forSeriesID id: Int) -> (watched: Int?, total: Int?) {
    let rowPattern = "data-id=\"\(id)\""
    guard let rowStart = card.range(of: rowPattern) else { return (nil, nil) }
    let rowStartIndex = rowStart.lowerBound
    let tail = card[rowStartIndex...]
    guard let rowEnd = tail.range(of: "</tr>") else { return (nil, nil) }
    let row = tail[..<rowEnd.lowerBound]
    guard let cell = row.range(of: #"data-name="episodes">([^<]+)"#, options: .regularExpression) else {
      return (nil, nil)
    }
    let numbers = row[cell].filter { $0.isNumber || $0 == "/" }.split(separator: "/")
    guard numbers.count == 2,
          let watched = Int(numbers[0]),
          let total = Int(numbers[1])
    else { return (nil, nil) }
    return (watched, total)
  }

  private static func statusCode(in card: String) -> Int? {
    let pattern = #"data-status="(\d+)""#
    guard let range = card.range(of: pattern, options: .regularExpression) else { return nil }
    let digits = card[range].filter(\.isNumber)
    return Int(digits)
  }

  private static func seriesIDs(in card: String) -> [Int] {
    let pattern = #"data-id="(\d+)""#
    var ids: [Int] = []
    var searchStart = card.startIndex
    while let range = card.range(of: pattern, options: .regularExpression, range: searchStart..<card.endIndex) {
      let digits = card[range].filter(\.isNumber)
      if let id = Int(digits) { ids.append(id) }
      searchStart = range.upperBound
    }
    return ids
  }


  /// Sets a series' animelist status (or removes it when `status` is nil), optionally with the
  /// watched-episode count (`UsersRates[episodes]` — the site tracks "N / total" per series).
  public func setStatus(
    seriesID: Int,
    status: Anime365AnimelistStatus?,
    episodesWatched: Int? = nil
  ) async throws {
    // Any site page carries the global csrf token; the animelist edit form needs it plus the
    // session cookie (both live in the site client's cookie store).
    let page = try await siteClient.performRawRequest(with: SitePageRequest())
    guard let csrf = CSRFPageParser.csrfToken(from: String(decoding: page, as: UTF8.self)) else {
      throw MediaError.transport(.unknown)
    }
    _ = try await siteClient.performRawRequest(with: AnimelistEditRequest(
      csrf: csrf,
      seriesID: seriesID,
      status: status,
      episodesWatched: episodesWatched))
  }
}

/// `GET /animelist` — the user's animelist table (server-rendered for the session).
public struct AnimelistPageRequest: Endpoint {
  public init() {}
  public var path: String { "/animelist" }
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
  public let episodesWatched: Int?

  public init(
    csrf: String,
    seriesID: Int,
    status: Anime365AnimelistStatus?,
    episodesWatched: Int? = nil
  ) {
    self.csrf = csrf
    self.seriesID = seriesID
    self.status = status
    self.episodesWatched = episodesWatched
  }

  public var path: String { "/animelist/edit/\(seriesID)" }
  public var method: HTTPMethod { .post }
  public var bodyParameters: HTTPParameters? {
    var params: HTTPParameters = ["csrf": csrf]
    if let status {
      params["status"] = status.rawValue
    } else {
      params["status"] = 99 // the site's "remove from list" value
    }
    if let episodesWatched {
      params["UsersRates[episodes]"] = episodesWatched
    }
    return params
  }
}
