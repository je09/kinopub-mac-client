//
//  RecentSearchRepository.swift
//  KinoPubAppleClient
//
//  Persistence boundary for recently opened search results.
//

import Foundation
import KinoPubDomain

/// A recently opened search result, shown as a card in the "Recent" section.
struct RecentSearchItem: Codable, Identifiable, Hashable {
  let id: ContentID
  let title: String
  let subtitle: String
  let poster: String

  init(id: ContentID, title: String, subtitle: String, poster: String) {
    self.id = id
    self.title = title
    self.subtitle = subtitle
    self.poster = poster
  }

  private enum CodingKeys: String, CodingKey {
    case id
    case title
    case subtitle
    case poster
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    if let contentID = try? container.decode(ContentID.self, forKey: .id) {
      id = contentID
    } else {
      let legacyID = try container.decode(Int.self, forKey: .id)
      guard let contentID = ContentID(provider: .kinoPub, integerValue: legacyID) else {
        throw DecodingError.dataCorruptedError(
          forKey: .id,
          in: container,
          debugDescription: "Legacy recent-search identifier must be positive."
        )
      }
      id = contentID
    }
    title = try container.decode(String.self, forKey: .title)
    subtitle = try container.decode(String.self, forKey: .subtitle)
    poster = try container.decode(String.self, forKey: .poster)
  }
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
