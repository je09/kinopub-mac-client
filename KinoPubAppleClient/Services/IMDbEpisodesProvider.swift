//
//  IMDbEpisodesProvider.swift
//  KinoPubAppleClient
//
//  Resolves per-episode stills from IMDb's GraphQL (`title(id){episodes{episodes{edges{...}}}}`).
//  Anime365 has no per-episode artwork; the episode position (1..N) maps onto the anime365 episode
//  number. Best-effort: titles without indexed episode art yield an empty map.
//

import Foundation

/// Per-episode metadata from IMDb (title, runtime, still), keyed by episode position (1-based).
struct IMDbEpisodeInfo: Sendable, Equatable, Codable {
  let title: String?
  let durationSeconds: TimeInterval?
  let imageURL: URL?
}

/// Resolves episode metadata (title/runtime/still) for an IMDb id, keyed by episode position.
protocol IMDbEpisodesProviding: Sendable {
  func episodeMetadata(imdbID: String) async -> [Int: IMDbEpisodeInfo]
}

nonisolated struct NoopIMDbEpisodesProvider: IMDbEpisodesProviding {
  func episodeMetadata(imdbID: String) async -> [Int: IMDbEpisodeInfo] { [:] }
}

actor IMDbEpisodesProvider: IMDbEpisodesProviding {
  private let session: URLSession
  private var cache: [String: [Int: IMDbEpisodeInfo]] = [:]

  private nonisolated static let query = """
  query EpisodeStills($id: ID!) {
    title(id: $id) {
      episodes {
        episodes(first: 500) {
          edges {
            position
            node {
              titleText { text }
              runtime { seconds }
              primaryImage { url }
            }
          }
        }
      }
    }
  }
  """

  init(session: URLSession) {
    self.session = session
  }

  func episodeMetadata(imdbID: String) async -> [Int: IMDbEpisodeInfo] {
    if let cached = cache[imdbID] { return cached }

    guard let endpoint = URL(string: "https://api.graphql.imdb.com/") else { return [:] }
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("imdb-web-next-localized", forHTTPHeaderField: "x-imdb-client-name")
    request.httpBody = try? JSONEncoder().encode(RequestBody(
      operationName: "EpisodeStills",
      query: Self.query,
      variables: ["id": "tt\(imdbID)"]))

    guard let (data, response) = try? await session.data(for: request),
          let http = response as? HTTPURLResponse, http.statusCode == 200,
          let payload = try? JSONDecoder().decode(ResponseBody.self, from: data)
    else { return [:] }

    let metadata = payload.metadata
    cache[imdbID] = metadata
    return metadata
  }

  private struct RequestBody: Encodable {
    let operationName: String
    let query: String
    let variables: [String: String]
  }

  private struct ResponseBody: Decodable {
    struct Data: Decodable {
      struct Title: Decodable {
        struct Episodes: Decodable {
          struct Connection: Decodable {
            struct Edge: Decodable {
              struct Node: Decodable {
                struct TitleText: Decodable { let text: String? }
                struct Runtime: Decodable { let seconds: Int? }
                struct Image: Decodable { let url: String? }
                let titleText: TitleText?
                let runtime: Runtime?
                let primaryImage: Image?
              }
              let position: Int?
              let node: Node
            }
            let edges: [Edge]?
          }
          let episodes: Connection?
        }
        let episodes: Episodes?
      }
      let title: Title?
    }
    let data: Data?

    var metadata: [Int: IMDbEpisodeInfo] {
      var result: [Int: IMDbEpisodeInfo] = [:]
      for edge in (data?.title?.episodes?.episodes?.edges ?? []) {
        guard let position = edge.position, position > 0 else { continue }
        let node = edge.node
        result[position] = IMDbEpisodeInfo(
          title: node.titleText?.text,
          durationSeconds: node.runtime?.seconds.map(TimeInterval.init),
          imageURL: node.primaryImage?.url.flatMap(URL.init(string:)))
      }
      return result
    }
  }
}
