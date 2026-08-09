//
//  RecentSearchRepository.swift
//  KinoPubAppleClient
//
//  Persistence boundary for recently opened search results.
//

import Foundation

/// A recently opened search result, shown as a card in the "Recent" section.
struct RecentSearchItem: Codable, Identifiable, Hashable {
  let id: Int
  let title: String
  let subtitle: String
  let poster: String
}

protocol RecentSearchRepository: AnyObject {
  func load() -> [RecentSearchItem]
  func save(_ items: [RecentSearchItem])
  func clear()
}

final class UserDefaultsRecentSearchRepository: RecentSearchRepository {
  private static let key = "recentSearchItems"
  private static let limit = 12
  private let defaults: UserDefaults

  init(defaults: UserDefaults) {
    self.defaults = defaults
  }

  func load() -> [RecentSearchItem] {
    guard let data = defaults.data(forKey: Self.key),
      let items = try? JSONDecoder().decode([RecentSearchItem].self, from: data)
    else { return [] }
    return items
  }

  func save(_ items: [RecentSearchItem]) {
    guard let data = try? JSONEncoder().encode(Array(items.prefix(Self.limit))) else { return }
    defaults.set(data, forKey: Self.key)
  }

  func clear() {
    defaults.removeObject(forKey: Self.key)
  }
}

final class InMemoryRecentSearchRepository: RecentSearchRepository {
  private var items: [RecentSearchItem]

  init(items: [RecentSearchItem] = []) {
    self.items = items
  }

  func load() -> [RecentSearchItem] { items }
  func save(_ items: [RecentSearchItem]) { self.items = items }
  func clear() { items = [] }
}
