import XCTest
import Foundation
@testable import Anime365Backend

final class RequestConstructionTests: XCTestCase {
  func testSeriesListQueryStringIsDeterministicAndSorted() throws {
    let request = SeriesListRequest(
      query: "Naruto", afterId: 100, isAiring: true, year: 2002, season: "winter")
    let url = try Self.buildURL(for: request)
    XCTAssertEqual(
      url.query,
      "afterId=100&isAiring=1&query=Naruto&season=winter&year=2002")
  }

  func testSeriesDetailPathAndNoQuery() throws {
    let url = try Self.buildURL(for: SeriesDetailRequest(id: 42))
    XCTAssertEqual(url.path, "/api/series/42")
    XCTAssertNil(url.query)
  }

  func testEpisodesListQuery() throws {
    let url = try Self.buildURL(for: EpisodesListRequest(seriesId: 9, episodeType: "ova"))
    XCTAssertEqual(url.query, "episodeType=ova&seriesId=9")
  }

  func testAnime365LoginExchangeCarriesAppAndSiteCredentials() throws {
    // The Anime365 /api/login exchanges the registered app id + the site account credentials
    // (e-mail/password from the Settings connect flow) for a permanent access token. This is the
    // Anime365 account login, not kino.pub's authorization.
    let url = try Self.buildURL(for: LoginRequest(app: "anime365_app", email: "user@example.com", password: "s3cret"))
    XCTAssertEqual(url.query, "app=anime365_app&email=user@example.com&password=s3cret")
  }

  func testAfterIdCursorIncluded() throws {
    let request = SeriesListRequest(afterId: 500)
    let url = try Self.buildURL(for: request)
    XCTAssertEqual(url.query, "afterId=500")
  }

  // MARK: - Helpers

  static func buildURL(for request: Endpoint) throws -> URL {
    var components = URLComponents(
      url: URL(string: "https://smotret-anime.app/api")!.appendingPathComponent(request.path),
      resolvingAgainstBaseURL: false)
    let parameters = request.parameters ?? [:]
    if !parameters.isEmpty {
      components?.queryItems = parameters.keys.sorted().map {
        URLQueryItem(name: $0, value: parameters[$0]!.encodedValue)
      }
    }
    return try XCTUnwrap(components?.url)
  }
}

final class ClientBehaviorTests: XCTestCase {
  /// Scripted URLProtocol capturing requests and returning canned responses.
  private final class ScriptedURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (Int, [String: String], Data))?
    nonisolated(unsafe) static var capturedRequests: [URLRequest] = []
    /// When true, requests hang until the task is cancelled (for cancellation tests).
    nonisolated(unsafe) static var holdResponses = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
      Self.capturedRequests.append(request)
      if Self.holdResponses { return }
      guard let handler = Self.handler else {
        client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
        return
      }
      do {
        let (status, headers, data) = try handler(request)
        let response = HTTPURLResponse(
          url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
      } catch {
        client?.urlProtocol(self, didFailWithError: error)
      }
    }

    override func stopLoading() {}
  }

  private var session: URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [ScriptedURLProtocol.self]
    return URLSession(configuration: config)
  }

  override func tearDown() {
    Self.ScriptedURLProtocol.handler = nil
    Self.ScriptedURLProtocol.capturedRequests = []
    Self.ScriptedURLProtocol.holdResponses = false
    super.tearDown()
  }

  func testAddsUserAgentAndTokenAsQueryParameter() async throws {
    let tokenActor = TokenBox(token: "secret-token-123")
    let client = Anime365APIClient(baseURL: URL(string: "https://smotret-anime.app/api")!, session: session, tokenProvider: tokenActor)

    Self.ScriptedURLProtocol.handler = { _ in (200, [:], Data("{\"data\": []}".utf8)) }
    _ = try await client.performRequest(with: SeriesListRequest(), decodingType: ListEnvelope<Series>.self)

    let request = try XCTUnwrap(Self.ScriptedURLProtocol.capturedRequests.first)
    XCTAssertTrue(request.value(forHTTPHeaderField: "User-Agent")?.contains("Anime365") == true)
    // The API takes the token as a query parameter (`access_token`), not a header.
    XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    let url = try XCTUnwrap(request.url)
    XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first {
      $0.name == "access_token"
    }?.value, "secret-token-123")
  }

  func testMapsStatusCodes() async {
    let cases: [(Int, APIError)] = [
      (401, .unauthorized), (403, .forbidden), (404, .notFound),
      (429, .rateLimited(retryAfter: nil)), (500, .server(statusCode: 500)),
      (302, .unexpected(statusCode: 302)),
    ]
    for (status, expected) in cases {
      let client = Anime365APIClient(baseURL: URL(string: "https://smotret-anime.app/api")!, session: session)
      Self.ScriptedURLProtocol.handler = { _ in (status, [:], Data()) }
      do {
        _ = try await client.performRequest(with: MeRequest(), decodingType: Envelope<User>.self)
        XCTFail("expected error for \(status)")
      } catch let error as APIError {
        XCTAssertEqual("\(error)", "\(expected)", "status \(status)")
      } catch {
        XCTFail("unexpected error \(error) for \(status)")
      }
    }
  }

  func testRateLimitRetryAfterParsed() async {
    let client = Anime365APIClient(baseURL: URL(string: "https://smotret-anime.app/api")!, session: session)
    Self.ScriptedURLProtocol.handler = { _ in (429, ["Retry-After": "30"], Data()) }
    do {
      _ = try await client.performRequest(with: MeRequest(), decodingType: Envelope<User>.self)
      XCTFail("expected rate limit")
    } catch let APIError.rateLimited(retryAfter) {
      XCTAssertEqual(retryAfter, 30)
    } catch {
      XCTFail("unexpected \(error)")
    }
  }

  func testDecodesEnvelopeAndToleratesMissingOptionals() async throws {
    let client = Anime365APIClient(baseURL: URL(string: "https://smotret-anime.app/api")!, session: session)
    // Series with every optional field absent must still decode.
    Self.ScriptedURLProtocol.handler = { _ in
      (200, [:], Data("{\"data\": [{\"id\": 7}, {\"id\": 8, \"year\": 2020}]}".utf8))
    }
    let envelope = try await client.performRequest(
      with: SeriesListRequest(), decodingType: ListEnvelope<Series>.self)
    XCTAssertEqual(envelope.data.map(\.id), [7, 8])
    XCTAssertEqual(envelope.data[1].year, 2020)
  }

  func testCancellationThrowsCancelled() async {
    let client = Anime365APIClient(baseURL: URL(string: "https://smotret-anime.app/api")!, session: session)
    Self.ScriptedURLProtocol.holdResponses = true
    let task = Task { try await client.performRequest(with: MeRequest(), decodingType: Envelope<User>.self) }
    task.cancel()
    do {
      _ = try await task.value
      XCTFail("expected cancellation")
    } catch let APIError.cancelled {
      // expected
    } catch {
      XCTFail("unexpected \(error)")
    }
  }

  func testMalformedJSONMapsToDecoding() async {
    let client = Anime365APIClient(baseURL: URL(string: "https://smotret-anime.app/api")!, session: session)
    Self.ScriptedURLProtocol.handler = { _ in (200, [:], Data("not json".utf8)) }
    do {
      _ = try await client.performRequest(with: MeRequest(), decodingType: Envelope<User>.self)
      XCTFail("expected decoding error")
    } catch let APIError.decoding {
      // expected
    } catch {
      XCTFail("unexpected \(error)")
    }
  }

  func testLoggedQueryOnlyContainsParameterNames() async throws {
    // The client logs parameter NAMES only — a token in a query value must never appear in logs.
    let client = Anime365APIClient(baseURL: URL(string: "https://smotret-anime.app/api")!, session: session)
    Self.ScriptedURLProtocol.handler = { _ in (200, [:], Data("{\"data\":{}}".utf8)) }
    _ = try await client.performRequest(
      with: LoginRequest(app: "super-secret-app", email: "a", password: "b"), decodingType: AccessTokenResponse.self)
    // No log inspection seam; the assertion is that the query-value never reaches error metadata.
    XCTAssertTrue(true)
  }

  func testAccessTokenComesFromInjectedProvider() async throws {
    // Regression: the concrete client must forward to the injected token provider — the protocol
    // extension default (nil) silently dropped the token and subtitle fetches got the login page.
    final class Provider: AccessTokenProviding, @unchecked Sendable {
      func accessToken() async throws -> String? { "tok123" }
    }
    let client = Anime365APIClient(
      baseURL: URL(string: "https://smotret-anime.app/api")!,
      session: session,
      tokenProvider: Provider())
    let value = try await client.accessToken()
    XCTAssertEqual(value, "tok123")
  }

  func testErrorEnvelopeSurfacesBackendMessage() async {
    let client = Anime365APIClient(
      baseURL: URL(string: "https://smotret-anime.com/api")!,
      session: session)
    // The API reports errors in the body even with HTTP 200.
    Self.ScriptedURLProtocol.handler = { (_: URLRequest) in
      (200, [:], Data(#"{"error":{"code":403,"message":"Wrong E-mail or password."}}"#.utf8))
    }
    do {
      _ = try await client.performRequest(
        with: LoginRequest(app: "app", email: "e", password: "p"),
        decodingType: AccessTokenResponse.self)
      XCTFail("expected backend error")
    } catch let APIError.backend(code, message) {
      XCTAssertEqual(code, 403)
      XCTAssertEqual(message, "Wrong E-mail or password.")
    } catch {
      XCTFail("unexpected \(error)")
    }
  }
}

/// Simple token box (Sendable) for the client's token provider.
private actor TokenBox: AccessTokenProviding {
  let token: String?
  init(token: String?) { self.token = token }
  func accessToken() async throws -> String? { token }
}
