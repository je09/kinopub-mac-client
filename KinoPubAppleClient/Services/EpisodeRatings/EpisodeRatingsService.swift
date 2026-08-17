import Foundation

nonisolated struct EpisodeRatingKey: Hashable, Sendable {
  let season: Int
  let episode: Int
}

/// Per-episode IMDb ratings for a title, keyed by `(season, episode)`.
///
/// `imdbID` is the bare-digit id (`0096697`), NOT an `Int` — the leading zeros are significant and
/// `IMDbTitleID.tconst` needs them (or re-pads them) to build a `tconst` IMDb resolves.
nonisolated protocol EpisodeRatingsService: Sendable {
  func ratings(imdbID: String) async throws -> [EpisodeRatingKey: Double]
}

nonisolated struct NoopEpisodeRatingsService: EpisodeRatingsService {
  func ratings(imdbID: String) async throws -> [EpisodeRatingKey: Double] { [:] }
}

actor IMDbEpisodeRatingsService: EpisodeRatingsService {
  private let session: URLSession
  private var cache: [String: [EpisodeRatingKey: Double]] = [:]

  init(session: URLSession) {
    self.session = session
  }

  func ratings(imdbID: String) async throws -> [EpisodeRatingKey: Double] {
    // Cache on the normalized tconst so `96697` and `0096697` share one entry.
    let tconst = IMDbTitleID.tconst(imdbID)
    if let cached = cache[tconst] { return cached }

    guard let endpoint = URL(string: "https://api.graphql.imdb.com/") else {
      throw URLError(.badURL)
    }
    var ratings: [EpisodeRatingKey: Double] = [:]
    var after: String?
    // The API hard-caps the episode list at 250 edges per request (verified: `first: 500` still
    // returns 250 with `hasNextPage: true`), so long series must be walked with cursor pagination.
    while true {
      var request = URLRequest(url: endpoint)
      request.httpMethod = "POST"
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.setValue("imdb-web-next-localized", forHTTPHeaderField: "x-imdb-client-name")
      request.httpBody = try JSONEncoder().encode(RequestBody(
        operationName: "EpisodeRatings",
        query: Self.query,
        variables: .init(id: tconst, first: Self.pageSize, after: after)))

      let result: (Data, URLResponse)
      do {
        result = try await session.data(for: request)
      } catch {
        // First page failures propagate (matches the old single-request semantics); a failed
        // continuation page keeps what was already collected instead of discarding it.
        if after == nil { throw error }
        break
      }
      guard let http = result.1 as? HTTPURLResponse, http.statusCode == 200 else {
        if after == nil { throw URLError(.badServerResponse) }
        break
      }
      let payload = try JSONDecoder().decode(ResponseBody.self, from: result.0)
      guard let connection = payload.data?.title?.episodes?.episodes else { break }
      for edge in connection.edges {
        guard let rating = edge.node.ratingsSummary?.aggregateRating,
              let display = edge.node.series?.displayableEpisodeNumber,
              let seasonText = display.displayableSeason?.displayableProperty?.value?.plainText,
              let season = Int(seasonText),
              let episode = display.episodeNumber?.episodeNumber.flatMap(Int.init)
        else { continue }
        ratings[EpisodeRatingKey(season: season, episode: episode)] = rating
      }
      // Last page when the server reports no next page, omits pageInfo, or repeats the cursor
      // (a defensive stop so a misbehaving server cannot spin the loop).
      guard connection.pageInfo?.hasNextPage == true,
            let next = connection.pageInfo?.endCursor,
            !next.isEmpty,
            next != after
      else { break }
      after = next
    }
    cache[tconst] = ratings
    return ratings
  }

  /// Requested edges per page; the API caps responses at 250 regardless of `first`.
  private static let pageSize = 250

  private static let query = """
  query EpisodeRatings($id: ID!, $first: Int!, $after: ID) {
    title(id: $id) {
      episodes {
        episodes(first: $first, after: $after) {
          edges {
            node {
              ratingsSummary { aggregateRating }
              series {
                displayableEpisodeNumber {
                  displayableSeason { displayableProperty { value { plainText } } }
                  episodeNumber { episodeNumber }
                }
              }
            }
          }
          pageInfo { hasNextPage endCursor }
        }
      }
    }
  }
  """
}

private extension IMDbEpisodeRatingsService {
  struct RequestBody: Encodable {
    let operationName: String
    let query: String
    let variables: Variables
  }
  struct Variables: Encodable { let id: String; let first: Int; let after: String? }
  struct ResponseBody: Decodable { let data: DataPayload? }
  struct DataPayload: Decodable { let title: Title? }
  struct Title: Decodable { let episodes: EpisodesContainer? }
  struct EpisodesContainer: Decodable { let episodes: EpisodeConnection? }
  struct EpisodeConnection: Decodable { let edges: [Edge]; let pageInfo: PageInfo? }
  struct PageInfo: Decodable { let hasNextPage: Bool?; let endCursor: String? }
  struct Edge: Decodable { let node: Node }
  struct Node: Decodable { let ratingsSummary: RatingSummary?; let series: SeriesInfo? }
  struct RatingSummary: Decodable { let aggregateRating: Double? }
  struct SeriesInfo: Decodable { let displayableEpisodeNumber: DisplayableEpisodeNumber? }
  struct DisplayableEpisodeNumber: Decodable {
    let displayableSeason: DisplayableSeason?
    let episodeNumber: EpisodeNumber?
  }
  struct DisplayableSeason: Decodable { let displayableProperty: DisplayableProperty? }
  struct DisplayableProperty: Decodable { let value: TextValue? }
  struct TextValue: Decodable { let plainText: String? }
  struct EpisodeNumber: Decodable { let episodeNumber: String? }
}
