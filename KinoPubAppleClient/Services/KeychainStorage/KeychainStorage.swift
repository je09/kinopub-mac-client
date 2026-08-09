//
//  KeychainStorage.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 27.07.2023.
//

import Foundation

nonisolated protocol KeyRepresentable: Sendable {
  var rawValue: String { get }
}

nonisolated struct Key<Value>: KeyRepresentable, Sendable {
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

