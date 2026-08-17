//
//  IMDbSearchProvider.swift
//  KinoPubAppleClient
//
//  Resolves an IMDb title id by search. Uses IMDb's production suggestion endpoint
//  (v3.sg.media-imdb.com/suggestion) — the same autocomplete the IMDb site itself uses. It indexes
//  alternate titles, so romaji anime names ("sousou no frieren") resolve to the anime's entry.
//
//  Strategy (verified against the live API, ~100% on common anime):
//  1. try each term variant (romaji → english → local)
//  2. candidates: type ∈ {TV series, feature} with a year
//  3. priority: TV series + year±1 → any type + year±1 → first TV series → nil
//
//  Best-effort: an unresolvable title returns nil (no trailer, no cross-provider link) and never
//  blocks the page. Results are cached per term.
//

import Foundation

/// Resolves an IMDb id from title terms + a reference year.
protocol IMDbSearchProviding: Sendable {
  func imdbID(terms: [String], year: Int?) async -> String?
}

nonisolated struct NoopIMDbSearchProvider: IMDbSearchProviding {
  func imdbID(terms: [String], year: Int?) async -> String? { nil }
}

actor IMDbSearchProvider: IMDbSearchProviding {
  private let session: URLSession
  private var cache: [String: String?] = [:]

  init(session: URLSession) {
    self.session = session
  }

  func imdbID(terms: [String], year: Int?) async -> String? {
    for term in terms {
      let normalized = Self.normalize(term)
      guard !normalized.isEmpty else { continue }
      if let cached = cache[normalized] { return cached }
      var id = await resolve(term: normalized, year: year)
      if id == nil {
        id = await resolveViaGraphQL(term: term, year: year)
      }
      if id == nil {
        // Long romaji spellings can miss the IMDb title ("Azumanga Daiou ..." vs "Azumanga Daioh");
        // the first word is the most stable token.
        let firstWord = term.split(separator: " ").first.map(String.init) ?? term
        if firstWord != term {
          id = await resolveViaGraphQL(term: firstWord, year: year)
        }
      }
      cache[normalized] = id
      if id != nil { return id }
    }
    return nil
  }

  private func resolve(term: String, year: Int?) async -> String? {
    guard let endpoint = URL(string: "https://v3.sg.media-imdb.com/suggestion/x/\(term).json")
    else { return nil }
    let request = URLRequest(url: endpoint)
    guard let (data, response) = try? await session.data(for: request),
          let http = response as? HTTPURLResponse, http.statusCode == 200,
          let payload = try? JSONDecoder().decode(ResponseBody.self, from: data)
    else { return nil }

    // Type in {TV series, feature} and a year present.
    let candidates = (payload.d ?? []).filter(Self.isUsable)

    if let year {
      // TV series within ±1 year of the reference year is the strongest signal.
      if let best = Self.tvSeriesWithin(year: year, in: candidates) {
        return Self.normalizedID(best.id)
      }
      if let best = Self.anyWithin(year: year, in: candidates) {
        return Self.normalizedID(best.id)
      }
    }
    return Self.normalizedID(candidates.first(where: { $0.kind == "TV series" })?.id)
  }

  /// Fallback: IMDb's advanced title search (indexes titles the suggestion endpoint misses).
  private func resolveViaGraphQL(term: String, year: Int?) async -> String? {
    guard let endpoint = URL(string: "https://api.graphql.imdb.com/") else { return nil }
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("imdb-web-next-localized", forHTTPHeaderField: "x-imdb-client-name")
    request.httpBody = try? JSONEncoder().encode(GraphQLBody(
      query: Self.graphQLQuery,
      variables: ["c": ["titleTextConstraint": ["searchTerm": term]]]))
    guard let (data, response) = try? await session.data(for: request),
          let http = response as? HTTPURLResponse, http.statusCode == 200,
          let payload = try? JSONDecoder().decode(GraphQLResponse.self, from: data)
    else { return nil }
    let candidates = payload.candidates
    if let year {
      if let best = candidates.first(where: { $0.isSeries == true && Self.year($0.year, near: year) }) {
        return best.id
      }
      if let best = candidates.first(where: { Self.year($0.year, near: year) }) {
        return best.id
      }
    }
    return candidates.first(where: { $0.isSeries == true })?.id
  }

  /// IMDb aggregate rating (0–10) for a resolved id.
  func rating(imdbID: String) async -> Double? {
    guard let endpoint = URL(string: "https://api.graphql.imdb.com/") else { return nil }
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("imdb-web-next-localized", forHTTPHeaderField: "x-imdb-client-name")
    request.httpBody = try? JSONEncoder().encode(RatingBody(variables: ["id": IMDbTitleID.tconst(imdbID)]))
    guard let (data, response) = try? await session.data(for: request),
          let http = response as? HTTPURLResponse, http.statusCode == 200,
          let payload = try? JSONDecoder().decode(RatingResponse.self, from: data)
    else { return nil }
    return payload.rating
  }

  private struct RatingBody: Encodable {
    let operationName = "Rating"
    let query = """
    query Rating($id: ID!) {
      title(id: $id) { ratingsSummary { aggregateRating } }
    }
    """
    let variables: [String: String]
  }

  private struct RatingResponse: Decodable {
    struct Data: Decodable {
      struct Title: Decodable {
        struct RatingsSummary: Decodable { let aggregateRating: Double? }
        let ratingsSummary: RatingsSummary?
      }
      let title: Title?
    }
    let data: Data?
    var rating: Double? { data?.title?.ratingsSummary?.aggregateRating }
  }

  private nonisolated static let graphQLQuery = """
  query Search($c: AdvancedTitleSearchConstraints!) {
    advancedTitleSearch(first: 6, constraints: $c) {
      edges {
        node {
          title {
            id
            titleText { text }
            releaseYear { year }
            titleType { isSeries }
          }
        }
      }
    }
  }
  """

  private struct GraphQLBody: Encodable {
    let query: String
    let variables: [String: [String: [String: String]]]
  }

  private struct GraphQLResponse: Decodable {
    struct Data: Decodable {
      struct Search: Decodable {
        struct Edge: Decodable {
          struct Node: Decodable {
            struct Title: Decodable {
              struct TitleText: Decodable { let text: String? }
              struct ReleaseYear: Decodable { let year: Int? }
              struct TitleType: Decodable { let isSeries: Bool? }
              let id: String?
              let titleText: TitleText?
              let releaseYear: ReleaseYear?
              let titleType: TitleType?
            }
            let title: Title
          }
          let node: Node
        }
        let edges: [Edge]?
      }
      let advancedTitleSearch: Search?
    }
    let data: Data?

    struct Candidate {
      let id: String?
      let year: Int?
      let isSeries: Bool?
    }

    var candidates: [Candidate] {
      (data?.advancedTitleSearch?.edges ?? []).compactMap { edge in
        let title = edge.node.title
        return Candidate(
          id: GraphQLResponse.normalizeID(title.id),
          year: title.releaseYear?.year,
          isSeries: title.titleType?.isSeries)
      }
    }

    static func normalizeID(_ id: String?) -> String? {
      guard let id else { return nil }
      return id.hasPrefix("tt") ? String(id.dropFirst(2)) : id
    }
  }

  private nonisolated static func isUsable(_ item: ResultItem) -> Bool {
    (item.kind == "TV series" || item.kind == "feature") && item.year != nil
  }

  private nonisolated static func tvSeriesWithin(year reference: Int, in candidates: [ResultItem]) -> ResultItem? {
    candidates.first { $0.kind == "TV series" && Self.year($0.year, near: reference) }
  }

  private nonisolated static func anyWithin(year reference: Int, in candidates: [ResultItem]) -> ResultItem? {
    candidates.first { Self.year($0.year, near: reference) }
  }

  private nonisolated static func year(_ candidate: Int?, near reference: Int) -> Bool {
    guard let candidate else { return false }
    return abs(candidate - reference) <= 1
  }

  /// Suggestion ids come back as "tt123456"; consumers (the IMDb trailer provider) prepend "tt",
  /// so strip the prefix once here.
  private nonisolated static func normalizedID(_ id: String?) -> String? {
    guard let id else { return nil }
    return id.hasPrefix("tt") ? String(id.dropFirst(2)) : id
  }

  private nonisolated static func normalize(_ term: String) -> String {
    term
      .lowercased()
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: " ", with: "+")
      .replacingOccurrences(of: "/", with: "+")
  }

  private struct ResultItem: Decodable {
    let id: String?
    let kind: String?
    let year: Int?
    enum CodingKeys: String, CodingKey {
      case id
      case kind = "q"
      case year = "y"
    }
  }

  private struct ResponseBody: Decodable {
    let d: [ResultItem]?
  }
}
