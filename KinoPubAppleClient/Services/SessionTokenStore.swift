//
//  SessionTokenStore.swift
//  KinoPubAppleClient
//
//  Provider-scoped access-token storage (ADR-0003 §5): keys are namespaced by provider so logging
//  out of one provider never touches another's token. The token never leaves this store.
//

import Foundation
import Anime365Data
import KinoPubDomain

actor SessionTokenStore: SessionTokenStoring {
  private let storage: KeychainStorage

  init(storage: KeychainStorage) {
    self.storage = storage
  }

  private struct TokenKey: Codable {
    let token: String
  }

  private func key(for providerID: ProviderID) -> Key<TokenKey> {
    // Namespaced by provider (and implicitly account-scoped through the provider session).
    Key<TokenKey>(rawValue: "provider.\(providerID.rawValue).accessToken")
  }

  func store(_ token: String?, for providerID: ProviderID) async {
    if let token, !token.isEmpty {
      storage.setObject(TokenKey(token: token), for: key(for: providerID))
    } else {
      storage.setObject(nil as TokenKey?, for: key(for: providerID))
    }
  }

  func token(for providerID: ProviderID) async -> String? {
    storage.object(for: key(for: providerID))?.token
  }
}
