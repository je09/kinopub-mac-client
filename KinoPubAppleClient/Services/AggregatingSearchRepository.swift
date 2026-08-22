//
//  AggregatingSearchRepository.swift
//  KinoPubAppleClient
//
//  "All providers" title search (ADR-0003): fans out to every provider's SearchRepository, merges
//  duplicates by TitleIdentity keeping the highest-ranked provider's entry, and tolerates a
//  provider failing (its results are simply absent). Person searches and the recommendation
//  filter stay kino.pub-only, so detail shelves are not flooded with the other catalog.
//

import Foundation
import KinoPubDomain

struct AggregatingSearchRepository: SearchRepository {
  private let providers: [any SearchRepository]
  /// Live ranking source: re-read on every search so the Sources settings priority applies
  /// immediately, not only after a relaunch.
  private let currentRanking: @MainActor () -> ProviderRanking
  /// Resolves the true base entry of a franchise group for the collapse; nil keeps the
  /// first-seen fallback (no network is added for providers without a franchise).
  private let franchise: (any FranchiseProviding)?

  init(
    providers: [any SearchRepository],
    currentRanking: @escaping @MainActor () -> ProviderRanking,
    franchise: (any FranchiseProviding)? = nil
  ) {
    self.providers = providers
    self.currentRanking = currentRanking
    self.franchise = franchise
  }

  func search(query: String, field: SearchField, page: Int?) async throws -> Page<MediaSummary> {
    let pages = await Self.fanOut(providers) { try await $0.search(query: query, field: field, page: page) }
    let ranking = await currentRanking()
    let items = await TitleMerger.merge(
      pages.flatMap(\.items), ranking: ranking, franchise: franchise)
    return Page(
      items: items,
      total: items.count,
      current: page ?? 1,
      perPage: pages.first?.perPage ?? 50)
  }

  func filter(_ query: CatalogQuery, page: Int?) async throws -> Page<MediaSummary> {
    // Recommendations and browse cards are kino.pub-detail features; do not mix catalogs here.
    guard let kino = providers.first else {
      return Page(items: [], total: 0, current: page ?? 1, perPage: 50)
    }
    return try await kino.filter(query, page: page)
  }

  func genres() async throws -> [Genre] {
    guard let kino = providers.first else { return [] }
    return try await kino.genres()
  }

  /// Runs the operation on every provider, keeping successes and skipping failures (partial
  /// provider failure is modeled explicitly as "that provider contributed nothing").
  private static func fanOut<T: Sendable>(
    _ providers: [any SearchRepository],
    _ operation: @escaping @Sendable (any SearchRepository) async throws -> T
  ) async -> [T] {
    await withTaskGroup(of: T?.self) { group in
      for provider in providers {
        group.addTask {
          try? await operation(provider)
        }
      }
      var results: [T] = []
      for await result in group {
        if let result { results.append(result) }
      }
      return results
    }
  }
}
