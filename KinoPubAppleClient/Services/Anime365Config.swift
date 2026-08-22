//
//  Anime365Config.swift
//  KinoPubAppleClient
//
//  Anime365 API-client settings: the registered `app` id from the site's /api/clients page
//  (per the OpenAPI docs it is public, not a secret). Read live by the auth adapter so edits in
//  Settings apply without restarting. `UserDefaults` is thread-safe; the unchecked Sendable
//  wrapper is the Swift-6 spelling for that fact.
//

import Foundation

nonisolated final class Anime365Config: @unchecked Sendable {
  static let appIDKey = "anime365.appID"
  /// The registered API-client id for this app (from smotret-anime.com/api/clients).
  static let defaultAppID = "app-53addd5f56965ab687b03e18"

  private let defaults: UserDefaults

  init(defaults: UserDefaults) {
    self.defaults = defaults
  }

  /// The registered API-client id (defaults to the app's client; editable in Settings).
  func appID() -> String {
    defaults.string(forKey: Self.appIDKey) ?? Self.defaultAppID
  }

  func setAppID(_ value: String) {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
      defaults.removeObject(forKey: Self.appIDKey)
    } else {
      defaults.set(trimmed, forKey: Self.appIDKey)
    }
  }
}
