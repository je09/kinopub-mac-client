import Foundation
import os

/// Supplies the access token for authenticated requests (injected at composition, never stored
/// in endpoints).
public protocol AccessTokenProviding: Sendable {
  func accessToken() async throws -> String?
}

/// A narrow seam for the Anime365 transport, mirroring the kino.pub client shape so adapters in
/// the app can use the same dependency pattern.
public protocol HTTPClient: Sendable {
  func performRequest<T: Decodable>(
    with requestData: Endpoint,
    decodingType: T.Type
  ) async throws -> T

  /// Executes a request and returns the raw body (used by flows that exchange HTML forms, e.g. the
  /// site login). Status mapping and cookie handling are identical to JSON requests.
  func performRawRequest(with requestData: Endpoint) async throws -> Data

  /// The session access token, when the client authenticates with one. Used to sign URLs that
  /// AVFoundation fetches directly (e.g. subtitle files), which bypass the client itself.
  func accessToken() async throws -> String?

  /// Fetches a site URL (not an `/api` endpoint) with the client's session cookies and WITHOUT
  /// the access token. Used for assets that require the logged-in session (e.g. `/translations/vtt`).
  func performSiteRequest(url: URL) async throws -> Data
}

public extension HTTPClient {
  func accessToken() async throws -> String? { nil }
  func performSiteRequest(url: URL) async throws -> Data {
    let (data, _) = try await URLSession.shared.data(from: url)
    return data
  }
}

/// Cancellation-aware HTTP client for the Anime365 API.
///
/// - Adds a meaningful `User-Agent` and the access token header.
/// - Maps 401/403/404/429/5xx to `APIError`.
/// - Logs request metadata with credentials redacted.
public final class Anime365APIClient: HTTPClient, @unchecked Sendable {
  /// Base URL, e.g. `https://smotret-anime.app/api`.
  public let baseURL: URL
  public let userAgent: String
  private let session: URLSession
  private let tokenProvider: (any AccessTokenProviding)?

  public init(
    baseURL: URL,
    userAgent: String = "pTV 2.0 (macOS; Anime365)",
    session: URLSession,
    tokenProvider: (any AccessTokenProviding)? = nil
  ) {
    self.baseURL = baseURL
    self.userAgent = userAgent
    self.session = session
    self.tokenProvider = tokenProvider
  }

  public func performRequest<T: Decodable>(
    with requestData: Endpoint,
    decodingType: T.Type
  ) async throws -> T {
    let data = try await performRawRequest(with: requestData)
    // The API reports errors as `{"error": {...}}` even with HTTP 2xx; surface them before decoding.
    if let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data),
       let code = envelope.error?.code
    {
      throw APIError.backend(code: code, message: envelope.error?.message ?? "API error \(code)")
    }
    do {
      return try JSONDecoder().decode(T.self, from: data)
    } catch {
      throw APIError.decoding(error)
    }
  }

  /// The session access token, when the client authenticates with one. Used to sign URLs that
  /// AVFoundation fetches directly (e.g. subtitle files), which bypass the client itself.
  public func accessToken() async throws -> String? {
    try await tokenProvider?.accessToken()
  }

  /// Fetches a site URL (not an `/api` endpoint) with the client's session cookies and WITHOUT
  /// the access token query injection. Used for assets that require the logged-in session
  /// (e.g. `/translations/vtt`, fetched with the token already in the URL).
  public func performSiteRequest(url: URL) async throws -> Data {
    var request = URLRequest(url: url)
    request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
    request.timeoutInterval = 60
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
      throw APIError.unexpected(statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
    return data
  }

  public func performRawRequest(with requestData: Endpoint) async throws -> Data {
    var components = URLComponents(
      url: baseURL.appendingPathComponent(requestData.path),
      resolvingAgainstBaseURL: false)
    let parameters = requestData.parameters ?? [:]
    if !parameters.isEmpty {
      components?.queryItems = parameters.keys.sorted().compactMap { key in
        parameters[key].map { URLQueryItem(name: key, value: $0.encodedValue) }
      }
    }
    guard let url = components?.url else { throw APIError.invalidURL }

    var request = URLRequest(url: url)
    request.httpMethod = requestData.method.rawValue
    request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
    requestData.headers?.forEach { request.setValue($1, forHTTPHeaderField: $0) }
    request.timeoutInterval = 60
    if let body = requestData.bodyParameters, !body.isEmpty {
      request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
      request.httpBody = body.keys.sorted().compactMap { key in
        body[key].map { "\(Self.percentEncode(key))=\(Self.percentEncode($0.encodedValue))" }
      }.joined(separator: "&").data(using: .utf8)
    }
    if let token = try await tokenProvider?.accessToken(), !token.isEmpty,
       let url = request.url {
      // The API takes the token as a query parameter (`access_token`), not a header (per the
      // OpenAPI docs: "Данные пользователя и ссылки на видео (embed) требуют параметр access_token").
      var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
      var items = components?.queryItems ?? []
      items.append(URLQueryItem(name: "access_token", value: token))
      components?.queryItems = items
      request.url = components?.url
    }

    Self.log(request: request)

    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch is CancellationError {
      throw APIError.cancelled
    } catch let error as URLError where error.code == .cancelled {
      throw APIError.cancelled
    } catch {
      throw APIError.network(error)
    }

    guard let http = response as? HTTPURLResponse else {
      throw APIError.unexpected(statusCode: -1)
    }
    try Self.validate(statusCode: http.statusCode, headers: http.allHeaderFields)
    return data
  }

  private static func percentEncode(_ value: String) -> String {
    // Form-encoding: keep unreserved characters, percent-encode the rest.
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
  }

  // MARK: - Status mapping

  private static func validate(statusCode: Int, headers: [AnyHashable: Any]) throws {
    switch statusCode {
    case 200..<300:
      return
    case 401:
      throw APIError.unauthorized
    case 403:
      throw APIError.forbidden
    case 404:
      throw APIError.notFound
    case 429:
      let retryAfter = (headers["Retry-After"] as? String).flatMap(TimeInterval.init)
      throw APIError.rateLimited(retryAfter: retryAfter)
    case 500..<600:
      throw APIError.server(statusCode: statusCode)
    default:
      throw APIError.unexpected(statusCode: statusCode)
    }
  }

  // MARK: - Redacted logging

  /// Logs the method, path and parameter NAMES (never values — tokens/cookies stay out of logs).
  private static func log(request: URLRequest) {
    guard let url = request.url else { return }
    let parameterNames = (url.query?.split(separator: "&") ?? []).map {
      String($0.split(separator: "=", maxSplits: 1)[0])
    }
    let query = parameterNames.isEmpty ? "" : " [params: \(parameterNames.joined(separator: ","))]"
    Logger.api.debug("Anime365 \(request.httpMethod ?? "GET", privacy: .public) \(url.path, privacy: .public)\(query, privacy: .public)")
  }
}

/// The documented error envelope (`{"error": {"code": ..., "message": ...}}`).
private struct ErrorEnvelope: Decodable {
  struct Error: Decodable {
    let code: Int?
    let message: String?
  }
  let error: Error?
}

extension Logger {
  /// Redacted transport logging for the Anime365 client.
  static let api = Logger(subsystem: "com.kinopub.anime365", category: "api")
}
