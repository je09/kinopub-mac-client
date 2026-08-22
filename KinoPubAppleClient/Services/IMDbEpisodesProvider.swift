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
  query EpisodeStills($id: ID!, $first: Int!, $after: ID) {
    title(id: $id) {
      episodes {
        episodes(first: $first, after: $after) {
          edges {
            position
            node {
              titleText { text }
              runtime { seconds }
              primaryImage { url }
            }
          }
          pageInfo { hasNextPage endCursor }
        }
      }
    }
  }
  """

  /// Requested edges per page; the API caps responses at 250 regardless of `first`.
  private nonisolated static let pageSize = 250

  init(session: URLSession) {
    self.session = session
  }

  func episodeMetadata(imdbID: String) async -> [Int: IMDbEpisodeInfo] {
    if let cached = cache[imdbID] { return cached }

    guard let endpoint = URL(string: "https://api.graphql.imdb.com/") else { return [:] }
    var metadata: [Int: IMDbEpisodeInfo] = [:]
    var after: String?
    // The API hard-caps the episode list at 250 edges per request, so long series are walked
    // with cursor pagination; `position` counts globally across the pages (page 2 starts at 251),
    // so the position-keyed metadata merges unchanged.
    while true {
      var request = URLRequest(url: endpoint)
      request.httpMethod = "POST"
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.setValue("imdb-web-next-localized", forHTTPHeaderField: "x-imdb-client-name")
      request.httpBody = try? JSONEncoder().encode(RequestBody(
        operationName: "EpisodeStills",
        query: Self.query,
        variables: .init(id: IMDbTitleID.tconst(imdbID), first: Self.pageSize, after: after)))

      // Best-effort throughout: a failed page keeps what was already collected (the old
      // single-request behavior returned empty on failure; multi-page failures degrade to the
      // pages that did load). A broken body ends the walk like a terminal page.
      guard let (data, response) = try? await session.data(for: request),
            let http = response as? HTTPURLResponse, http.statusCode == 200,
            let payload = try? JSONDecoder().decode(ResponseBody.self, from: data),
            let connection = payload.data?.title?.episodes?.episodes
      else { break }

      for edge in connection.edges ?? [] {
        guard let position = edge.position, position > 0 else { continue }
        let node = edge.node
        metadata[position] = IMDbEpisodeInfo(
          title: node.titleText?.text,
          durationSeconds: node.runtime?.seconds.map(TimeInterval.init),
          imageURL: node.primaryImage?.url.flatMap(URL.init(string:)))
      }
      guard connection.pageInfo?.hasNextPage == true,
            let next = connection.pageInfo?.endCursor,
            !next.isEmpty,
            next != after
      else { break }
      after = next
    }
    cache[imdbID] = metadata
    return metadata
  }

  private struct RequestBody: Encodable {
    let operationName: String
    let query: String
    let variables: Variables
  }

  private struct Variables: Encodable {
    let id: String
    let first: Int
    let after: String?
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
            struct PageInfo: Decodable { let hasNextPage: Bool?; let endCursor: String? }
            let edges: [Edge]?
            let pageInfo: PageInfo?
          }
          let episodes: Connection?
        }
        let episodes: Episodes?
      }
      let title: Title?
    }
    let data: Data?
  }
}