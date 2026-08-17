import Foundation
import XCTest
@testable import KinoPub

/// IMDb's GraphQL API caps `episodes(first:)` at 250 edges per request and requires walking with
/// `after` cursors (`pageInfo.hasNextPage`/`endCursor`). These tests pin the pagination behavior
/// of the two episode providers so a long series (5+ seasons, >250 episodes) never loses the
/// episodes past the first page.
@MainActor
final class EpisodePaginationTests: XCTestCase {

  override func setUp() {
    super.setUp()
    StubIMDbURLProtocol.reset()
  }

  // MARK: - Episode ratings

  func testRatingsWalkAllPagesOfLongSeries() async throws {
    // 250 edges on page 1 + 34 on page 2 (a >250-episode, 11-season series).
    StubIMDbURLProtocol.ratingsPages = [
      (after: nil, edges: ratingsPage(seasons: 1...10, perSeason: 25), endCursor: "Y3Vyc29yMQ==", hasNext: true),
      (after: "Y3Vyc29yMQ==", edges: ratingsPage(seasons: 11...11, perSeason: 34), endCursor: "Y3Vyc29yMg==", hasNext: false),
    ]

    let service = IMDbEpisodeRatingsService(session: stubSession())
    let ratings = try await service.ratings(imdbID: 1234567)

    XCTAssertEqual(ratings.count, 284)
    XCTAssertEqual(ratings[.init(season: 1, episode: 1)], 8.91)
    XCTAssertEqual(ratings[.init(season: 10, episode: 25)], 8.25)
    XCTAssertEqual(ratings[.init(season: 11, episode: 34)], 8.24)
    // Two pages walked: the request with the first page's cursor must have been made.
    XCTAssertEqual(StubIMDbURLProtocol.requestCount, 2)
    XCTAssertEqual(
      StubIMDbURLProtocol.requestCursors, [nil, "Y3Vyc29yMQ=="],
      "expected cursor request list")
  }

  func testRatingsServeFromCacheWithoutRefetch() async throws {
    StubIMDbURLProtocol.ratingsPages = [
      (after: nil, edges: ratingsPage(seasons: 1...1, perSeason: 20), endCursor: nil, hasNext: false),
    ]
    let service = IMDbEpisodeRatingsService(session: stubSession())
    _ = try await service.ratings(imdbID: 1234567)
    _ = try await service.ratings(imdbID: 1234567)
    XCTAssertEqual(StubIMDbURLProtocol.requestCount, 1, "second call must be cache-served")
  }

  func testRatingsShortSeriesSingleRequest() async throws {
    StubIMDbURLProtocol.ratingsPages = [
      (after: nil, edges: ratingsPage(seasons: 1...2, perSeason: 10), endCursor: "Y3Vyc29yMQ==", hasNext: false),
    ]
    let service = IMDbEpisodeRatingsService(session: stubSession())
    let ratings = try await service.ratings(imdbID: 1234567)
    XCTAssertEqual(ratings.count, 20)
    XCTAssertEqual(StubIMDbURLProtocol.requestCount, 1)
  }

  // MARK: - Episode stills/metadata

  func testEpisodeMetadataWalkAllPagesKeepingGlobalPositions() async {
    // Positions are global across pages: page 1 is 1..250, page 2 continues at 251.
    StubIMDbURLProtocol.stillsPages = [
      (after: nil, positions: Array(1...250), endCursor: "Y3Vyc29yMQ==", hasNext: true),
      (after: "Y3Vyc29yMQ==", positions: Array(251...284), endCursor: "Y3Vyc29yMg==", hasNext: false),
    ]
    let provider = IMDbEpisodesProvider(session: stubSession())
    let metadata = await provider.episodeMetadata(imdbID: 1234567)

    XCTAssertEqual(metadata.count, 284)
    XCTAssertEqual(metadata[1]?.title, "Episode 1")
    XCTAssertEqual(metadata[250]?.title, "Episode 250")
    XCTAssertEqual(metadata[251]?.title, "Episode 251")
    XCTAssertEqual(metadata[284]?.title, "Episode 284")
    XCTAssertEqual(StubIMDbURLProtocol.requestCount, 2)
  }

  func testEpisodeMetadataSingleRequestForShortSeries() async {
    StubIMDbURLProtocol.stillsPages = [
      (after: nil, positions: Array(1...40), endCursor: nil, hasNext: false),
    ]
    let provider = IMDbEpisodesProvider(session: stubSession())
    let metadata = await provider.episodeMetadata(imdbID: 1234567)
    XCTAssertEqual(metadata.count, 40)
    XCTAssertEqual(StubIMDbURLProtocol.requestCount, 1)
  }

  // MARK: - Fixtures

  private func stubSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [StubIMDbURLProtocol.self]
    return URLSession(configuration: config)
  }

  private func ratingsPage(seasons: ClosedRange<Int>, perSeason: Int) -> [[String: Any]] {
    var edges: [[String: Any]] = []
    for season in seasons {
      for episode in 1...perSeason {
        edges.append([
          "node": [
            "ratingsSummary": ["aggregateRating": 9.0 - Double(season) * 0.1 + Double(episode) * 0.01],
            "series": [
              "displayableEpisodeNumber": [
                "displayableSeason": ["displayableProperty": ["value": ["plainText": "\(season)"]]],
                "episodeNumber": ["episodeNumber": "\(episode)"],
              ],
            ],
          ],
        ])
      }
    }
    return edges
  }
}

/// Scripted URLProtocol standing in for `api.graphql.imdb.com`. Serves the queued page matching
/// the request's `variables.after` cursor and records the request body for assertions.
private final class StubIMDbURLProtocol: URLProtocol {
  nonisolated(unsafe) static var requestCount = 0
  nonisolated(unsafe) static var requestCursors: [String?] = []
  nonisolated(unsafe) static var ratingsPages: [(after: String?, edges: [[String: Any]], endCursor: String?, hasNext: Bool)] = []
  nonisolated(unsafe) static var stillsPages: [(after: String?, positions: [Int], endCursor: String?, hasNext: Bool)] = []

  static func reset() {
    requestCount = 0
    requestCursors = []
    ratingsPages = []
    stillsPages = []
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    guard let body = request.httpBody,
          let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
          let variables = json["variables"] as? [String: Any] else {
      client?.urlProtocol(self, didFailWithError: URLError(.badURL))
      return
    }
    let cursor = variables["after"] as? String
    Self.requestCount += 1
    Self.requestCursors.append(cursor)

    let operation = (json["operationName"] as? String) ?? ""
    let payload = operation == "EpisodeRatings"
      ? ratingsResponse(after: cursor)
      : stillsResponse(after: cursor)
    let data = try! JSONSerialization.data(withJSONObject: payload)
    let response = HTTPURLResponse(
      url: request.url ?? URL(string: "https://api.graphql.imdb.com")!,
      statusCode: 200,
      httpVersion: nil,
      headerFields: ["Content-Type": "application/json"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: data)
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}

  private func ratingsResponse(after: String?) -> [String: Any] {
    let page = Self.ratingsPages.first { $0.after == after } ?? Self.ratingsPages[0]
    return [
      "data": [
        "title": [
          "episodes": [
            "episodes": [
              "edges": page.edges,
              "pageInfo": [
                "hasNextPage": page.hasNext,
                "endCursor": page.endCursor as Any,
              ],
            ],
          ],
        ],
      ],
    ]
  }

  private func stillsResponse(after: String?) -> [String: Any] {
    let page = Self.stillsPages.first { $0.after == after } ?? Self.stillsPages[0]
    let edges = page.positions.map { position -> [String: Any] in
      [
        "position": position,
        "node": [
          "titleText": ["text": "Episode \(position)"],
          "runtime": ["seconds": 1440],
          "primaryImage": ["url": "https://img.example/\(position).jpg"],
        ],
      ]
    }
    return [
      "data": [
        "title": [
          "episodes": [
            "episodes": [
              "edges": edges,
              "pageInfo": [
                "hasNextPage": page.hasNext,
                "endCursor": page.endCursor as Any,
              ],
            ],
          ],
        ],
      ],
    ]
  }
}