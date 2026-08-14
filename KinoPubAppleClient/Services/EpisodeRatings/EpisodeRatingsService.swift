import Foundation

nonisolated struct EpisodeRatingKey: Hashable, Sendable {
  let season: Int
  let episode: Int
}

nonisolated protocol EpisodeRatingsService: Sendable {
  func ratings(imdbID: Int) async throws -> [EpisodeRatingKey: Double]
}

nonisolated struct NoopEpisodeRatingsService: EpisodeRatingsService {
  func ratings(imdbID: Int) async throws -> [EpisodeRatingKey: Double] { [:] }
}

actor IMDbEpisodeRatingsService: EpisodeRatingsService {
  private let session: URLSession
  private var cache: [Int: [EpisodeRatingKey: Double]] = [:]

  init(session: URLSession) {
    self.session = session
  }

  func ratings(imdbID: Int) async throws -> [EpisodeRatingKey: Double] {
    if let cached = cache[imdbID] { return cached }

    guard let endpoint = URL(string: "https://api.graphql.imdb.com/") else {
      throw URLError(.badURL)
    }
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("imdb-web-next-localized", forHTTPHeaderField: "x-imdb-client-name")
    request.httpBody = try JSONEncoder().encode(RequestBody(
      operationName: "EpisodeRatings",
      query: Self.query,
      variables: .init(id: "tt\(imdbID)")))

    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
      throw URLError(.badServerResponse)
    }
    let payload = try JSONDecoder().decode(ResponseBody.self, from: data)
    let edges = payload.data?.title?.episodes?.episodes?.edges ?? []
    let pairs: [(EpisodeRatingKey, Double)] = edges.compactMap { edge in
      guard let rating = edge.node.ratingsSummary?.aggregateRating,
            let display = edge.node.series?.displayableEpisodeNumber,
            let seasonText = display.displayableSeason?.displayableProperty?.value?.plainText,
            let season = Int(seasonText),
            let episode = display.episodeNumber?.episodeNumber.flatMap(Int.init)
      else { return nil }
      return (EpisodeRatingKey(season: season, episode: episode), rating)
    }
    let ratings = Dictionary(uniqueKeysWithValues: pairs)
    cache[imdbID] = ratings
    return ratings
  }

  private static let query = """
  query EpisodeRatings($id: ID!) {
    title(id: $id) {
      episodes {
        episodes(first: 999) {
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
  struct Variables: Encodable { let id: String }
  struct ResponseBody: Decodable { let data: DataPayload? }
  struct DataPayload: Decodable { let title: Title? }
  struct Title: Decodable { let episodes: EpisodesContainer? }
  struct EpisodesContainer: Decodable { let episodes: EpisodeConnection? }
  struct EpisodeConnection: Decodable { let edges: [Edge] }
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
