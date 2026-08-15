import Foundation

/// Supported HTTP verbs for the Anime365 transport.
public enum HTTPMethod: String, Sendable {
  case get = "GET"
  case post = "POST"

  public var isSafe: Bool { self == .get }
}

/// A value that can be encoded deterministically in a URL query.
public protocol HTTPParameterValue: Sendable {
  var encodedValue: String { get }
}

extension String: HTTPParameterValue { public var encodedValue: String { self } }
extension Int: HTTPParameterValue { public var encodedValue: String { String(self) } }
extension Double: HTTPParameterValue { public var encodedValue: String { String(self) } }
extension Bool: HTTPParameterValue { public var encodedValue: String { self ? "1" : "0" } }

public typealias HTTPParameters = [String: any HTTPParameterValue]

/// Immutable, fully typed transport request produced from an endpoint.
public struct HTTPRequest: Sendable {
  public let path: String
  public let method: HTTPMethod
  public let headers: [String: String]
  public let parameters: HTTPParameters

  public init(
    path: String,
    method: HTTPMethod,
    headers: [String: String] = [:],
    parameters: HTTPParameters = [:]
  ) {
    self.path = path
    self.method = method
    self.headers = headers
    self.parameters = parameters
  }
}

/// A request the Anime365 API can execute. Implementations declare the path and query parameters.
public protocol Endpoint: Sendable {
  var path: String { get }
  var method: HTTPMethod { get }
  /// Query parameters (GET) or form-encoded body (POST when `bodyParameters` is set).
  var parameters: HTTPParameters? { get }
  /// Form-encoded body for POST endpoints (e.g. the site login form).
  var bodyParameters: HTTPParameters? { get }
  /// Extra headers (e.g. the API token) — appended by the client, so endpoints stay token-free.
  var headers: [String: String]? { get }
}

public extension Endpoint {
  var method: HTTPMethod { .get }
  var parameters: HTTPParameters? { nil }
  var bodyParameters: HTTPParameters? { nil }
  var headers: [String: String]? { nil }
  var httpRequest: HTTPRequest {
    HTTPRequest(
      path: path,
      method: method,
      headers: headers ?? [:],
      parameters: parameters ?? [:])
  }
}
