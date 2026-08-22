import Foundation

/// `GET /me` — the current user.
public struct MeRequest: Endpoint {
  public init() {}
  public var path: String { "/me" }
}
