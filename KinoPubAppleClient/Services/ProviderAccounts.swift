//
//  ProviderAccounts.swift
//  KinoPubAppleClient
//
//  Provider-account statuses for the Sources settings screen. Lives in Services so the view never
//  branches on provider identities: it renders whatever `ProviderPreferenceStore.orderedProviders`
//  contains and asks this helper for each provider's status and connectability.
//

import Foundation
import KinoPubDomain

@MainActor
final class ProviderAccounts: ObservableObject {
  private let authState: AuthState
  private let sessions: ProviderSessionStore
  private let anime365Credentials: Anime365CredentialsBox?
  /// Mirror of the per-provider statuses the settings screen observes. The view observes this
  /// object, so the mirror must be published explicitly — the internal session store's own
  /// changes would not re-render the screen otherwise.
  @Published private(set) var sessionStatuses: [ProviderID: ProviderSessionStatus] = [:]

  init(authState: AuthState, sessions: ProviderSessionStore, anime365Credentials: Anime365CredentialsBox? = nil) {
    self.authState = authState
    self.sessions = sessions
    self.anime365Credentials = anime365Credentials
  }

  /// Session status for a provider (the primary provider reads `AuthState`).
  func status(for providerID: ProviderID) -> ProviderSessionStatus {
    switch providerID {
    case .kinoPub:
      return authState.userState == .authorized ? .authorized : .unauthorized
    default:
      return sessionStatuses[providerID] ?? sessions.session(for: providerID).status
    }
  }

  private func refreshStatuses() {
    sessionStatuses = sessions.sessions.mapValues(\.status)
  }

  /// Re-reads each provider's stored session (offline-safe); the settings screen calls this
  /// on appear so the Connected/expired states reflect the actual keychain state.
  func loadSessions() async {
    await sessions.load()
    refreshStatuses()
  }

  /// Whether a provider can be connected from this screen (the primary provider uses its own
  /// first-run/auth flow).
  func canConnect(_ providerID: ProviderID) -> Bool {
    providerID != .kinoPub && status(for: providerID) == .unauthorized
  }

  /// Whether connecting this provider from Settings needs the credentials prompt (kino.pub uses
  /// device activation; Anime365 signs in with site credentials).
  func requiresCredentialsConnect(_ providerID: ProviderID) -> Bool {
    providerID == .anime365
  }

  func connect(_ providerID: ProviderID) async throws {
    try await sessions.connect(providerID)
    refreshStatuses()
  }

  /// Connects the Anime365 account using site credentials (transient — cleared after use). Only
  /// the Anime365 provider supports credential-based connect from Settings.
  func connectWithCredentials(email: String, password: String) async throws {
    await anime365Credentials?.set(email: email, password: password)
    try await sessions.connect(.anime365)
    refreshStatuses()
  }

  func disconnect(_ providerID: ProviderID) async {
    await sessions.disconnect(providerID)
    refreshStatuses()
  }
}

extension ProviderID {
  /// User-facing provider name (Services-side so Views never spell provider identities).
  var displayName: String {
    switch rawValue {
    case ProviderID.kinoPub.rawValue: return "Kino.pub"
    case ProviderID.anime365.rawValue: return "Anime365"
    default: return rawValue
    }
  }
}
