//
//  BundleConfiguration.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 26.07.2023.
//

import Foundation

nonisolated final class BundleConfiguration: Configuration, Sendable {
  
  var clientID: String {
    value(for: "ClientID")
  }
  
  var clientSecret: String {
    value(for: "ClientSecret")
  }
  
  var baseURL: String {
    value(for: "BaseURL")
  }
  
  private func value(for key: String) -> String {
    guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
          !value.isEmpty
    else {
      preconditionFailure("Missing or invalid Info.plist configuration value: \(key)")
    }
    return value
  }
}
