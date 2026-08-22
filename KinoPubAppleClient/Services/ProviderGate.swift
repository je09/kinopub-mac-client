//
//  ProviderGate.swift
//  KinoPubAppleClient
//
//  Call-time authorization gate for secondary providers, plus the decorators that apply it to the
//  provider-neutral contracts. Lives in Services so the merge points never reach for a session
//  store themselves.
//

import Foundation
import KinoPubDomain

/// Answers "is this provider signed in right now?".
///
/// A secondary provider (Anime365) must contribute nothing while it is signed out — no search
/// results, no home shelves, no watching rows, no locally-stored entries resolved back into
/// summaries. The check has to happen per call, not once at composition: the provider stack is
/// wired at launch, but the user connects and disconnects it from Settings while the app runs.
///
/// Downloads are deliberately outside this gate: files already on disk stay playable, so the
/// detail/playback path for an already-downloaded title is not gated.
nonisolated struct ProviderGate: Sendable {
  private let authorized: @Sendable (ProviderID) async -> Bool

  init(authorized: @escaping @Sendable (ProviderID) async -> Bool) {
    self.authorized = authorized
  }

  func isAuthorized(_ providerID: ProviderID) async -> Bool {
    await authorized(providerID)
  }

  /// Open gate for graphs without a session store (previews, unit fixtures).
  static let alwaysAuthorized = ProviderGate { _ in true }

  /// Reads the live session state, loading the stored sessions on first use.
  @MainActor
  static func live(_ sessions: ProviderSessionStore) -> ProviderGate {
    ProviderGate { providerID in
      await sessions.loadIfNeeded()
      return await sessions.session(for: providerID).status == .authorized
    }
  }
}

/// A provider's search results, suppressed entirely while that provider is signed out.
nonisolated struct GatedSearchRepository: SearchRepository {
  private let wrapped: any SearchRepository
  private let providerID: ProviderID
  private let gate: ProviderGate

  init(wrapping wrapped: any SearchRepository, providerID: ProviderID, gate: ProviderGate) {
    self.wrapped = wrapped
    self.providerID = providerID
    self.gate = gate
  }

  func search(query: String, field: SearchField, page: Int?) async throws -> Page<MediaSummary> {
    guard await gate.isAuthorized(providerID) else {
      return Page(items: [], total: 0, current: page ?? 1, perPage: 50)
    }
    return try await wrapped.search(query: query, field: field, page: page)
  }

  func filter(_ query: CatalogQuery, page: Int?) async throws -> Page<MediaSummary> {
    guard await gate.isAuthorized(providerID) else {
      return Page(items: [], total: 0, current: page ?? 1, perPage: 50)
    }
    return try await wrapped.filter(query, page: page)
  }

  func genres() async throws -> [Genre] {
    guard await gate.isAuthorized(providerID) else { return [] }
    return try await wrapped.genres()
  }
}

/// Franchise resolution for a provider, suppressed while that provider is signed out.
nonisolated struct GatedFranchiseProvider: FranchiseProviding {
  private let wrapped: any FranchiseProviding
  private let providerID: ProviderID
  private let gate: ProviderGate

  init(wrapping wrapped: any FranchiseProviding, providerID: ProviderID, gate: ProviderGate) {
    self.wrapped = wrapped
    self.providerID = providerID
    self.gate = gate
  }

  func franchise(for contentID: ContentID) async -> [FranchiseSeason] {
    guard await gate.isAuthorized(providerID) else { return [] }
    return await wrapped.franchise(for: contentID)
  }

  func seasonDetails(contentID: ContentID, season: FranchiseSeason) async -> MediaDetails? {
    guard await gate.isAuthorized(providerID) else { return nil }
    return await wrapped.seasonDetails(contentID: contentID, season: season)
  }
}
