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

  init(authState: AuthState, sessions: ProviderSessionStore) {
    self.authState = authState
    self.sessions = sessions
  }

  /// Session status for a provider (the primary provider reads `AuthState`).
  func status(for providerID: ProviderID) -> ProviderSessionStatus {
    switch providerID {
    case .kinoPub:
      return authState.userState == .authorized ? .authorized : .unauthorized
    default:
      return sessions.session(for: providerID).status
    }
  }

  /// Whether a provider can be connected from this screen (the primary provider uses its own
  /// first-run/auth flow).
  func canConnect(_ providerID: ProviderID) -> Bool {
    providerID != .kinoPub && status(for: providerID) == .unauthorized
  }

  func connect(_ providerID: ProviderID) async throws {
    try await sessions.connect(providerID)
  }

  func disconnect(_ providerID: ProviderID) async {
    await sessions.disconnect(providerID)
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
