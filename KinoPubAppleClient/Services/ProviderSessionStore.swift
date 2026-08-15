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
