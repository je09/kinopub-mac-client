//
//  AccessTokenServiceImpl.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 27.07.2023.
//

import Foundation
import KinoPubBackend

extension Key where Value: Token {
  nonisolated static var token: Key { .init(rawValue: "com.kunst.kinopub.token") }
}

nonisolated public final class AccessTokenServiceImpl: AccessTokenService, Sendable {
  
  private let storage: KeychainStorage
  
  init(storage: KeychainStorage) {
    self.storage = storage
  }
  
  func set<T>(token: T) where T: Token {
    storage.setObject(token, for: .token)
  }
  
  func token<T>() -> T? where T: Token {
    storage.object(for: .token)
  }
  
  func clear() {
    // Only this provider's token — the store is shared with per-provider sessions (ADR-0003 §5).
    storage.setObject(nil as AccessToken?, for: .token)
  }
  
}
