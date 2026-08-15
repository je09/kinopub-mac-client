import Foundation

/// `GET /api/login?app=&email=&password=` — exchanges the account credentials for a permanent
/// `access_token` (documented in the OpenAPI: "Обменяйте логин и пароль на токен"). The token
/// never expires (until the password changes). Password travels in the query per the docs; the
/// client logs only parameter NAMES, never values.
public struct LoginRequest: Endpoint {
  public let app: String
  public let email: String
  public let password: String

  public init(app: String, email: String, password: String) {
    self.app = app
    self.email = email
    self.password = password
  }

  public var path: String { "/login" }
  public var parameters: HTTPParameters? { ["app": app, "email": email, "password": password] }
}
