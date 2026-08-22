//
//  KeychainStorage.swift
//  KinoPubAppleClient
//

import Foundation

nonisolated struct Key<Value>: Sendable {
  public let rawValue: String
  public init(rawValue: String) {
    self.rawValue = rawValue
  }
}

nonisolated protocol KeychainStorage: Sendable {
  func object<Value>(for key: Key<Value>) -> Value? where Value: Codable
  func setObject<Value>(_ object: Value?, for key: Key<Value>) where Value: Codable
  func clear()
}

