//
//  KeychainStorageImpl.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 27.07.2023.
//

import Foundation
import KeychainAccess

nonisolated final class KeychainStorageImpl: KeychainStorage, @unchecked Sendable {

  private let lock = NSLock()
  private let keychain: Keychain
  
  // On macOS the legacy keychain prompts "… wants to use the keychain" on EVERY launch: the item's
  // ACL is tied to the app's code signature, which changes between (dev) builds, so "Always Allow"
  // never sticks. For a low-risk media-client token the conventional, prompt-free approach is plain
  // UserDefaults. Any token already in the keychain is migrated once (so the user stays logged in),
  // after which the keychain is never touched again → no more prompts.
  private let defaults: UserDefaults
  private let prefix = "secureStore."

  init(defaults: UserDefaults) {
    self.defaults = defaults
    self.keychain = Keychain(service: "com.kunst.kinopub")
  }
  
  func object<Value>(for key: Key<Value>) -> Value? where Value: Decodable, Value: Encodable {
    lock.withLock {
      if let data = defaults.data(forKey: prefix + key.rawValue) {
        return try? JSONDecoder().decode(Value.self, from: data)
      }
      if let data = try? keychain.getData(key.rawValue),
         let value = try? JSONDecoder().decode(Value.self, from: data)
      {
        defaults.set(data, forKey: prefix + key.rawValue)
        try? keychain.remove(key.rawValue)
        return value
      }
      return nil
    }
  }

  func setObject<Value>(_ object: Value?, for key: Key<Value>) where Value: Decodable, Value: Encodable {
    lock.withLock {
      guard let object, let data = try? JSONEncoder().encode(object) else {
        defaults.removeObject(forKey: prefix + key.rawValue)
        return
      }
      defaults.set(data, forKey: prefix + key.rawValue)
    }
  }

  func clear() {
    lock.withLock {
      for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
        defaults.removeObject(forKey: key)
      }
      try? keychain.removeAll()
    }
  }
}
