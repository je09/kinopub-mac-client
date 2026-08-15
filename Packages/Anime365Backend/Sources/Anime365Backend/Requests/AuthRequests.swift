import Foundation

/// `GET /me` — the current user.
public struct MeRequest: Endpoint {
  public init() {}
  public var path: String { "/me" }
}

/// `GET /accessToken?app=...` — a fresh access token for the current session.
public struct AccessTokenRequest: Endpoint {
  public let app: String
  public init(app: String) { self.app = app }
  public var path: String { "/accessToken" }
  public var parameters: HTTPParameters? { ["app": app] }
}
