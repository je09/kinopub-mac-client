//
//  ProviderSessionStore.swift
//  KinoPubAppleClient
//
//  Per-provider session map (ADR-0003 §5): each provider authenticates independently; logging out
//  of one never touches another's session. The store holds only `ProviderSessionState` — access
//  tokens live in the namespaced keychain store, never in observable state or logs.
//

import Foundation
import KinoPubDomain

@MainActor
final class ProviderSessionStore: ObservableObject {
  @Published private(set) var sessions: [ProviderID: ProviderSessionState] = [:]

  private let authenticators: [ProviderID: any ProviderAuthentication]
  /// De-dupes the launch load so concurrent first readers share one keychain pass.
  private var loadTask: Task<Void, Never>?

  init(authenticators: [ProviderID: any ProviderAuthentication]) {
    self.authenticators = authenticators
  }

  func session(for providerID: ProviderID) -> ProviderSessionState {
    sessions[providerID] ?? .unauthorized(providerID)
  }

  /// Providers that currently have an authorized session.
  var authorizedProviders: [ProviderID] {
    sessions.filter { $0.value.status == .authorized }.map(\.key)
  }

  /// Re-reads each provider's stored session (called on launch; offline-safe).
  func load() async {
    for (providerID, authenticator) in authenticators {
      sessions[providerID] = await authenticator.currentSession()
    }
    isLoaded = true
  }

  /// Whether `load()` has run at least once. Before that, `sessions` is empty and every provider
  /// reads as unauthorized — which is indistinguishable from a real signed-out state.
  private var isLoaded = false

  /// Loads the stored sessions once per launch, then returns immediately.
  ///
  /// The gate consults this before answering, because the sessions used to be read only when the
  /// Sources settings screen appeared: until the user opened Settings, a signed-in provider looked
  /// signed out to anything asking.
  func loadIfNeeded() async {
    if isLoaded { return }
    if let loadTask {
      await loadTask.value
      return
    }
    let task = Task { [weak self] in await self?.load() ?? () }
    loadTask = task
    await task.value
  }

  /// Full authorize flow (web login → token → profile).
  func connect(_ providerID: ProviderID) async throws {
    guard let authenticator = authenticators[providerID] else { return }
    sessions[providerID] = try await authenticator.authorize()
  }

  /// Re-validates a stored token (used when a request 401s).
  func refresh(_ providerID: ProviderID) async throws {
    guard let authenticator = authenticators[providerID] else { return }
    sessions[providerID] = try await authenticator.refresh()
  }

  /// Independent logout: only this provider's session clears.
  func disconnect(_ providerID: ProviderID) async {
    await authenticators[providerID]?.logout()
    sessions[providerID] = .unauthorized(providerID)
  }
}
