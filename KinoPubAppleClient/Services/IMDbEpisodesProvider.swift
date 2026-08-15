//
//  IMDbEpisodesProvider.swift
//  KinoPubAppleClient
//
//  Resolves per-episode stills from IMDb's GraphQL (`title(id){episodes{episodes{edges{...}}}}`).
//  Anime365 has no per-episode artwork; the episode position (1..N) maps onto the anime365 episode
//  number. Best-effort: titles without indexed episode art yield an empty map.
//

import Foundation

/// Resolves episode stills for an IMDb id, keyed by episode position (1-based).
protocol IMDbEpisodesProviding: Sendable {
  func episodeImages(imdbID: String) async -> [Int: URL]
}

nonisolated struct NoopIMDbEpisodesProvider: IMDbEpisodesProviding {
  func episodeImages(imdbID: String) async -> [Int: URL] { [:] }
}

actor IMDbEpisodesProvider: IMDbEpisodesProviding {
  private let session: URLSession
  private var cache: [String: [Int: URL]] = [:]

  private nonisolated static let query = """
  query EpisodeStills($id: ID!) {
    title(id: $id) {
      episodes {
        episodes(first: 500) {
          edges {
            position
            node {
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

  func episodeImages(imdbID: String) async -> [Int: URL] {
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

    let images = payload.images
    cache[imdbID] = images
    return images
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
                struct Image: Decodable { let url: String? }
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

    var images: [Int: URL] {
      var result: [Int: URL] = [:]
      for edge in (data?.title?.episodes?.episodes?.edges ?? []) {
        guard let position = edge.position, position > 0,
              let url = edge.node.primaryImage?.url,
              let parsed = URL(string: url)
        else { continue }
        result[position] = parsed
      }
      return result
    }
  }
}
