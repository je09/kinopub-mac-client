import Foundation

/// `GET /users/login` — the site login page (raw HTML; carries the CSRF token).
public struct LoginPageRequest: Endpoint {
  public init() {}
  public var path: String { "/users/login" }
}

/// `POST /users/login` — the site login form (email + password in the form body, never in the
/// query). Establishes the session cookie used by `/accessToken`.
public struct LoginFormRequest: Endpoint {
  public let csrf: String
  public let email: String
  public let password: String

  public init(csrf: String, email: String, password: String) {
    self.csrf = csrf
    self.email = email
    self.password = password
  }

  public var path: String { "/users/login" }
  public var method: HTTPMethod { .post }
  public var bodyParameters: HTTPParameters? { ["csrf": csrf, "email": email, "password": password] }
}

/// Extracts the `csrf` token from the login page HTML (`<input name="csrf" value="...">`).
public enum LoginPageParser {
  public static func csrfToken(from html: String) -> String? {
    let patterns = [
      // The site embeds csrf in the JS config (`"csrf":"..."`) and in the form input.
      #""csrf":"([^"]+)""#,
      #"name=["']csrf["'][^>]*value=["']([^"']+)"#,
      #"value=["']([^"']+)["'][^>]*name=["']csrf["']"#,
    ]
    for pattern in patterns {
      if let range = html.range(of: pattern, options: .regularExpression),
         let valueRange = html[range].range(of: #""([^"']+)""#, options: .regularExpression)
      {
        let value = html[valueRange].dropFirst().dropLast()
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return String(trimmed) }
      }
    }
    return nil
  }
}
