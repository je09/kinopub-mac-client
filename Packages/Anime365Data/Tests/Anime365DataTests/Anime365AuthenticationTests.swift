import XCTest
import Foundation
import Anime365Backend
import KinoPubDomain
@testable import Anime365Data

/// Scripted client handling `/accessToken` and `/me` with configurable outcomes.
private final class ScriptedAuthClient: HTTPClient, @unchecked Sendable {
  enum Behavior {
    case ok(token: String, user: User)
    case noToken
    case unauthorized
    case failing
  }

  var behavior: Behavior = .ok(token: "tok-123", user: User(isLogined: true, id: 7, name: "User", isPremium: false))
  /// The login page HTML served for `/users/login` raw requests.
  var loginPage = Data(#"<form><input name="csrf" value="tok-abc"></form>"#.utf8)
  private(set) var paths: [String] = []

  func performRawRequest(with requestData: Endpoint) async throws -> Data {
    paths.append(requestData.path)
    return loginPage
  }

  func performRequest<T: Decodable>(with requestData: Endpoint, decodingType: T.Type) async throws -> T {
    paths.append(requestData.path)
    switch behavior {
    case .ok(let token, let user):
      if requestData.path == "/accessToken" {
        return AccessTokenResponse(data: .init(accessToken: token)) as! T
      }
      return Envelope(data: user) as! T
    case .noToken:
      return AccessTokenResponse(data: .init(accessToken: nil)) as! T
    case .unauthorized:
      throw APIError.unauthorized
    case .failing:
      throw APIError.server(statusCode: 500)
    }
  }
}

private actor TokenMemory: SessionTokenStoring {
  private var tokens: [String: String] = [:]
  func store(_ token: String?, for providerID: ProviderID) async {
    tokens[providerID.rawValue] = token
  }
  func token(for providerID: ProviderID) async -> String? {
    tokens[providerID.rawValue]
  }
}

private actor ScriptedCredentials: CredentialsProviding {
  private var stored: (email: String, password: String)?
  func set(_ email: String, _ password: String) { stored = (email, password) }
  func credentials() async -> (email: String, password: String)? { stored }
}

final class Anime365AuthenticationTests: XCTestCase {
  private func adapter(
    client: ScriptedAuthClient,
    credentials: ScriptedCredentials = ScriptedCredentials(),
    tokens: TokenMemory = TokenMemory()
  ) -> (Anime365AuthenticationAdapter, ScriptedAuthClient, ScriptedCredentials, TokenMemory) {
    (Anime365AuthenticationAdapter(
      client: client,
      siteClient: client,
      appIDProvider: { "test-app" },
      credentials: credentials,
      tokens: tokens),
     client, credentials, tokens)
  }

  func testAuthorizeStoresTokenAndReturnsAuthorizedSession() async throws {
    let client = ScriptedAuthClient()
    client.loginPage = Data(#"<form><input name="csrf" value="tok-abc"></form>"#.utf8)
    let credentials = ScriptedCredentials()
    await credentials.set("user@example.com", "hunter2")
    let (adapter, _, _, tokens) = adapter(client: client, credentials: credentials)
    let session = try await adapter.authorize()

    XCTAssertEqual(session.status, .authorized)
    XCTAssertEqual(session.profile?.name, "User")
    XCTAssertFalse(session.profile?.isPremium ?? true)
    XCTAssertEqual(session.capabilities, Anime365AuthenticationAdapter.capabilities)
    // Favorites are an official API (discovered live), so bookmarks are present.
    XCTAssertTrue(session.capabilities.contains(.bookmarks))
    let stored = await tokens.token(for: .anime365)
    XCTAssertEqual(stored, "tok-123")
  }

  func testMissingCredentialsThrowsCancelledWithoutStoring() async {
    let credentials = ScriptedCredentials()
    let (adapter, _, _, tokens) = adapter(client: ScriptedAuthClient(), credentials: credentials)
    do {
      _ = try await adapter.authorize()
      XCTFail("expected cancellation")
    } catch let AuthenticationError.cancelled {
      let stored = await tokens.token(for: .anime365)
      XCTAssertNil(stored)
    } catch {
      XCTFail("unexpected \(error)")
    }
  }

  func testMissingTokenMapsToLoginRequired() async {
    let client = ScriptedAuthClient()
    client.behavior = .noToken
    let credentials = ScriptedCredentials()
    await credentials.set("user@example.com", "hunter2")
    let (adapter, _, _, _) = adapter(client: client, credentials: credentials)
    do {
      _ = try await adapter.authorize()
      XCTFail("expected loginRequired")
    } catch let AuthenticationError.loginRequired {
      // expected
    } catch {
      XCTFail("unexpected \(error)")
    }
  }

  func testUnauthorizedRefreshClearsTokenAndReturnsUnauthorized() async throws {
    let client = ScriptedAuthClient()
    client.behavior = .unauthorized
    let tokens = TokenMemory()
    await tokens.store("stale-token", for: .anime365)
    let (adapter, _, _, _) = adapter(client: client, tokens: tokens)

    let session = try await adapter.refresh()
    XCTAssertEqual(session.status, .unauthorized)
    let stored = await tokens.token(for: .anime365)
    XCTAssertNil(stored)
  }

  func testLogoutClearsToken() async {
    let tokens = TokenMemory()
    await tokens.store("tok", for: .anime365)
    let (adapter, _, _, _) = adapter(client: ScriptedAuthClient(), tokens: tokens)

    await adapter.logout()
    let stored = await tokens.token(for: .anime365)
    XCTAssertNil(stored)
    let session = await adapter.currentSession()
    XCTAssertEqual(session.status, .unauthorized)
  }

  func testNoTokenSessionIsUnauthorized() async {
    let (adapter, _, _, _) = adapter(client: ScriptedAuthClient())
    let session = await adapter.currentSession()
    XCTAssertEqual(session.status, .unauthorized)
  }

  func testFailureMapsToGenericError() async {
    let client = ScriptedAuthClient()
    client.behavior = .failing
    let credentials = ScriptedCredentials()
    await credentials.set("user@example.com", "hunter2")
    let (adapter, _, _, _) = adapter(client: client, credentials: credentials)
    do {
      _ = try await adapter.authorize()
      XCTFail("expected failure")
    } catch let AuthenticationError.failed {
      // expected
    } catch {
      XCTFail("unexpected \(error)")
    }
  }
}
