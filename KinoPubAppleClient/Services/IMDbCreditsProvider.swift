//
//  IMDbCreditsProvider.swift
//  KinoPubAppleClient
//
//  Resolves principal credits (cast + directors) from IMDb's GraphQL
//  (`title(id){principalCredits{category,credits}}`). Anime365 carries no cast/director data, so
//  the hero fills them from here once the IMDb id is known. Best-effort: empty on failure.
//

import Foundation

struct IMDbCredits: Sendable {
  let cast: [String]
  let directors: [String]
}

/// Resolves principal cast/director names for an IMDb id.
protocol IMDbCreditsProviding: Sendable {
  func credits(imdbID: String) async -> IMDbCredits
}

nonisolated struct NoopIMDbCreditsProvider: IMDbCreditsProviding {
  func credits(imdbID: String) async -> IMDbCredits { IMDbCredits(cast: [], directors: []) }
}

actor IMDbCreditsProvider: IMDbCreditsProviding {
  private let session: URLSession
  private var cache: [String: IMDbCredits] = [:]

  private nonisolated static let query = """
  query Credits($id: ID!) {
    title(id: $id) {
      principalCredits {
        category { id }
        credits { name { nameText { text } } }
      }
    }
  }
  """

  init(session: URLSession) {
    self.session = session
  }

  func credits(imdbID: String) async -> IMDbCredits {
    if let cached = cache[imdbID] { return cached }

    guard let endpoint = URL(string: "https://api.graphql.imdb.com/") else {
      return IMDbCredits(cast: [], directors: [])
    }
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("imdb-web-next-localized", forHTTPHeaderField: "x-imdb-client-name")
    request.httpBody = try? JSONEncoder().encode(RequestBody(
      operationName: "Credits",
      query: Self.query,
      variables: ["id": IMDbTitleID.tconst(imdbID)]))

    guard let (data, response) = try? await session.data(for: request),
          let http = response as? HTTPURLResponse, http.statusCode == 200,
          let payload = try? JSONDecoder().decode(ResponseBody.self, from: data)
    else { return IMDbCredits(cast: [], directors: []) }

    let credits = payload.credits
    cache[imdbID] = credits
    return credits
  }

  private struct RequestBody: Encodable {
    let operationName: String
    let query: String
    let variables: [String: String]
  }

  private struct ResponseBody: Decodable {
    struct Data: Decodable {
      struct Title: Decodable {
        struct Group: Decodable {
          struct Category: Decodable { let id: String? }
          struct Credit: Decodable {
            struct Name: Decodable {
              struct NameText: Decodable { let text: String? }
              let nameText: NameText?
            }
            let name: Name?
          }
          let category: Category?
          let credits: [Credit]?
        }
        let principalCredits: [Group]?
      }
      let title: Title?
    }
    let data: Data?

    var credits: IMDbCredits {
      var cast: [String] = []
      var directors: [String] = []
      for group in (data?.title?.principalCredits ?? []) {
        let names = (group.credits ?? [])
          .compactMap { $0.name?.nameText?.text?.trimmingCharacters(in: .whitespacesAndNewlines) }
          .filter { !$0.isEmpty }
        switch group.category?.id {
        case "cast": cast = Array(names.prefix(12))
        case "director": directors = Array(names.prefix(6))
        default: break
        }
      }
      return IMDbCredits(cast: cast, directors: directors)
    }
  }
}
