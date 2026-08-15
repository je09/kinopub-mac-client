//
//  ProviderPreferenceStore.swift
//  KinoPubAppleClient
//
//  User-configurable provider priority + bookmark-mirroring preference (ADR-0003). Lives in
//  Services; the composition root reads it and injects the ranking into aggregating adapters, so
//  Presentation only renders the reorder control and reads the capability back.
//

import Foundation
import KinoPubDomain

/// User preferences for multi-provider behavior.
@MainActor
final class ProviderPreferenceStore: ObservableObject {
  /// Ordered providers, highest priority first. Never empty (falls back to the default order).
  @Published private(set) var orderedProviders: [ProviderID]
  /// Whether bookmarks on a provider without a bookmarks API are also mirrored to a
  /// bookmark-capable provider (ADR-0003 §3).
  @Published private(set) var mirrorsBookmarksToCapableProvider: Bool

  private let defaults: UserDefaults

  private static let orderKey = "provider.preference.order"
  private static let mirrorKey = "provider.preference.mirrorBookmarks"

  /// Default order when nothing is configured: the incumbent first.
  static let defaultOrder: [ProviderID] = [.kinoPub, .anime365]

  init(
    defaults: UserDefaults = .standard,
    defaultOrder: [ProviderID] = ProviderPreferenceStore.defaultOrder
  ) {
    self.defaults = defaults
    let stored = defaults.stringArray(forKey: Self.orderKey) ?? []
    let ordered = stored.compactMap(ProviderID.init(rawValue:))
    self.orderedProviders = ordered.isEmpty ? defaultOrder : ordered
    self.mirrorsBookmarksToCapableProvider = defaults.bool(forKey: Self.mirrorKey)
  }

  /// The domain ranking value the aggregators consume.
  var ranking: ProviderRanking {
    ProviderRanking(order: orderedProviders)
  }

  /// The preferred provider for a title: the highest-ranked one among the candidates.
  func preferredProvider(in candidates: [ProviderID]) -> ProviderID? {
    ranking.preferredProvider(in: candidates)
  }

  func setOrder(_ providers: [ProviderID]) {
    guard !providers.isEmpty else { return }
    orderedProviders = providers
    defaults.set(providers.map(\.rawValue), forKey: Self.orderKey)
  }

  func move(_ provider: ProviderID, to index: Int) {
    var providers = orderedProviders
    guard let from = providers.firstIndex(of: provider) else { return }
    providers.remove(at: from)
    providers.insert(provider, at: min(max(index, 0), providers.count))
    setOrder(providers)
  }

  func setMirrorsBookmarks(_ enabled: Bool) {
    mirrorsBookmarksToCapableProvider = enabled
    defaults.set(enabled, forKey: Self.mirrorKey)
  }
}
