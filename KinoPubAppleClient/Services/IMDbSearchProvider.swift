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
      let id = await resolve(term: normalized, year: year)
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
