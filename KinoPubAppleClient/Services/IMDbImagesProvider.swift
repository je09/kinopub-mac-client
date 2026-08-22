//
//  IMDbImagesProvider.swift
//  KinoPubAppleClient
//
//  Fetches title stills/photos from IMDb's GraphQL (`title(id){images{...}}`). Providers without a
//  Kinopoisk id (Anime365) get their photo shelf from here; URLs are direct m.media-amazon.com
//  images. Best-effort: a failed fetch or a missing id yields [] and the shelf hides.
//

import Foundation

/// Resolves photo stills for an IMDb id.
protocol IMDbImagesProviding: Sendable {
  func stills(imdbID: String) async -> [MediaStill]
}

nonisolated struct NoopIMDbImagesProvider: IMDbImagesProviding {
  func stills(imdbID: String) async -> [MediaStill] { [] }
}

actor IMDbImagesProvider: IMDbImagesProviding {
  private let session: URLSession
  private var cache: [String: [MediaStill]] = [:]

  /// Backdrops first (wide images read best as stills), capped to a sane shelf size.
  private nonisolated static let stillLimit = 12

  private nonisolated static let query = """
  query Images($id: ID!) {
    title(id: $id) {
      images(first: 20) {
        edges {
          node {
            url
            width
            height
          }
        }
      }
    }
  }
  """

  init(session: URLSession) {
    self.session = session
  }

  func stills(imdbID: String) async -> [MediaStill] {
    if let cached = cache[imdbID] { return cached }

    guard let endpoint = URL(string: "https://api.graphql.imdb.com/") else { return [] }
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("imdb-web-next-localized", forHTTPHeaderField: "x-imdb-client-name")
    request.httpBody = try? JSONEncoder().encode(RequestBody(
      operationName: "Images",
      query: Self.query,
      variables: ["id": IMDbTitleID.tconst(imdbID)]))

    guard let (data, response) = try? await session.data(for: request),
          let http = response as? HTTPURLResponse, http.statusCode == 200,
          let payload = try? JSONDecoder().decode(ResponseBody.self, from: data)
    else { return [] }

    let stills = Array(payload.stills
      .sorted { ($0.aspect ?? 0) > ($1.aspect ?? 0) }   // backdrops (landscape) first
      .prefix(Self.stillLimit))
    cache[imdbID] = stills
    return stills
  }

  private struct RequestBody: Encodable {
    let operationName: String
    let query: String
    let variables: [String: String]
  }

  private struct ResponseBody: Decodable {
    struct Data: Decodable {
      struct Title: Decodable {
        struct Images: Decodable {
          struct Edge: Decodable {
            struct Node: Decodable {
              let url: String?
              let width: Int?
              let height: Int?
            }
            let node: Node
          }
          let edges: [Edge]?
        }
        let images: Images?
      }
      let title: Title?
    }
    let data: Data?

    var stills: [MediaStill] {
      (data?.title?.images?.edges ?? []).compactMap { edge in
        let node = edge.node
        guard let url = node.url, URL(string: url) != nil else { return nil }
        let aspect = (node.width.flatMap { w in node.height.map { h in Double(w) / Double(h) } })
        return MediaStill(
          id: url,
          imageUrl: url,
          previewUrl: url,
          aspect: aspect)
      }
    }
  }
}
