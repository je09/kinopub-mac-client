import Foundation

/// The current user as returned by `/me`.
public struct User: Codable, Hashable, Sendable {
  public let isLogined: Bool?
  public let id: Int?
  public let name: String?
  public let isPremium: Bool?
  public let premiumUntil: String?

  public init(
    isLogined: Bool? = nil,
    id: Int? = nil,
    name: String? = nil,
    isPremium: Bool? = nil,
    premiumUntil: String? = nil
  ) {
    self.isLogined = isLogined
    self.id = id
    self.name = name
    self.isPremium = isPremium
    self.premiumUntil = premiumUntil
  }
}
