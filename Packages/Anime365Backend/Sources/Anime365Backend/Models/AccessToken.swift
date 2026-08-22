import Foundation

/// `{ "data": { "access_token": "..." } }` from `/accessToken` (and `/login`).
public struct AccessTokenResponse: Codable, Hashable, Sendable {
  public struct Data: Codable, Hashable, Sendable {
    public let accessToken: String?

    private enum CodingKeys: String, CodingKey {
      case accessToken = "access_token"
    }

    public init(accessToken: String? = nil) {
      self.accessToken = accessToken
    }
  }

  public let data: Data?

  public init(data: Data? = nil) {
    self.data = data
  }
}
