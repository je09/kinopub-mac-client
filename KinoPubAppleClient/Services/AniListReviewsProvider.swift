//
//  AniListReviewsProvider.swift
//  KinoPubAppleClient
//
//  Fetches anime reviews from AniList's public GraphQL API. AniList is the only mainstream
//  anime-review source with an unauthenticated API (MAL and Shikimori reviews need OAuth), and
//  its ids match the anime365 `anilistId` external id. Best-effort: a failed fetch returns [].
//

import Foundation

/// A compact AniList review, mapped to the review shelf's display shape by the extras loader.
struct AniListReview: Identifiable, Hashable {
  let id: Int
  let summary: String
  let author: String
  let score: Int?
}

/// Resolves user reviews for an AniList anime id.
protocol ReviewsProviding: Sendable {
  func reviews(anilistID: Int) async -> [AniListReview]
}

nonisolated struct NoopReviewsProvider: ReviewsProviding {
  func reviews(anilistID: Int) async -> [AniListReview] { [] }
}

actor AniListReviewsProvider: ReviewsProviding {
  private let session: URLSession
  private var cache: [Int: [AniListReview]] = [:]

  private nonisolated static let query = """
  query Reviews($id: Int) {
    Media(id: $id, type: ANIME) {
      reviews(limit: 3) {
        nodes {
          id
          summary
          score
          user { name }
        }
      }
    }
  }
  """

  init(session: URLSession) {
    self.session = session
  }

  func reviews(anilistID: Int) async -> [AniListReview] {
    if let cached = cache[anilistID] { return cached }

    guard let endpoint = URL(string: "https://graphql.anilist.co") else { return [] }
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try? JSONEncoder().encode(RequestBody(
      query: Self.query,
      variables: ["id": anilistID]))

    guard let (data, response) = try? await session.data(for: request),
          let http = response as? HTTPURLResponse, http.statusCode == 200
    else { return [] }
    let payload = try? JSONDecoder().decode(ResponseBody.self, from: data)
    let reviews = payload?.reviews ?? []
    cache[anilistID] = reviews
    return reviews
  }

  private struct RequestBody: Encodable {
    let query: String
    let variables: [String: Int]
  }

  private struct ResponseBody: Decodable {
    struct Data: Decodable {
      struct Media: Decodable {
        struct Reviews: Decodable {
          struct Node: Decodable {
            struct User: Decodable { let name: String? }
            let id: Int
            let summary: String?
            let score: Int?
            let user: User?
          }
          let nodes: [Node]?
        }
        let reviews: Reviews?
      }
      let Media: Media?
    }
    let data: Data?

    var reviews: [AniListReview] {
      (data?.Media?.reviews?.nodes ?? []).compactMap { node in
        guard let summary = node.summary, !summary.isEmpty else { return nil }
        return AniListReview(
          id: node.id,
          summary: summary,
          author: node.user?.name ?? "AniList",
          score: node.score)
      }
    }
  }
}
