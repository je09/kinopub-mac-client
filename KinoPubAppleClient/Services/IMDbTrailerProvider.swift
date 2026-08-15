//
//  IMDbTrailerProvider.swift
//  KinoPubAppleClient
//
//  Resolves a title's trailer from IMDb's GraphQL (the same API surface the episode ratings use).
//  Best-effort: returns nil when the title has no indexed video. IMDb URLs are signed and expire.
//

import Foundation

/// Resolves a trailer URL for an IMDb id (e.g. "123456").
protocol TrailerProviding: Sendable {
  func trailerURL(imdbID: String) async -> URL?
}

nonisolated struct NoopTrailerProvider: TrailerProviding {
  func trailerURL(imdbID: String) async -> URL? { nil }
}

actor IMDbTrailerProvider: TrailerProviding {
  private let session: URLSession
  private var cache: [String: URL?] = [:]

  private nonisolated static let query = """
  query Trailer($id: ID!) {
    title(id: $id) {
      primaryVideos {
        edges {
          node {
            playbackURLs { url }
          }
        }
      }
    }
  }
  """

  init(session: URLSession) {
    self.session = session
  }

  func trailerURL(imdbID: String) async -> URL? {
    if let cached = cache[imdbID] { return cached }

    guard let endpoint = URL(string: "https://api.graphql.imdb.com/") else { return nil }
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("imdb-web-next-localized", forHTTPHeaderField: "x-imdb-client-name")
    request.httpBody = try? JSONEncoder().encode(RequestBody(
      operationName: "Trailer",
      query: Self.query,
      variables: ["id": "tt\(imdbID)"]))

    guard let (data, response) = try? await session.data(for: request),
          let http = response as? HTTPURLResponse, http.statusCode == 200
    else { return nil }
    let payload = try? JSONDecoder().decode(ResponseBody.self, from: data)
    let url = payload?.trailerURL
    cache[imdbID] = url
    return url
  }

  private struct RequestBody: Encodable {
    let operationName: String
    let query: String
    let variables: [String: String]
  }

  private struct ResponseBody: Decodable {
    struct Data: Decodable {
      struct Title: Decodable {
        struct VideoEdge: Decodable {
          struct Node: Decodable {
            struct PlaybackURL: Decodable { let url: String? }
            let playbackURLs: [PlaybackURL]?
          }
          let node: Node
        }
        let primaryVideos: Videos?
        struct Videos: Decodable {
          let edges: [VideoEdge]?
        }
      }
      let title: Title?
    }
    let data: Data?

    var trailerURL: URL? {
      guard let urls = data?.title?.primaryVideos?.edges?.flatMap({ $0.node.playbackURLs ?? [] }) else {
        return nil
      }
      // Prefer an mp4 rendition; fall back to any first URL.
      let candidates = urls.compactMap { $0.url }
      let mp4 = candidates.first { $0.contains(".mp4") }
      return (mp4 ?? candidates.first).flatMap(URL.init(string:))
    }
  }
}
