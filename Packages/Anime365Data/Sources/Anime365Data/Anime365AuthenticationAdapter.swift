import Foundation
import Anime365Backend
import KinoPubDomain

/// Stores/clears the provider's access token (namespaced by provider + account). The token never
/// appears in logs, analytics, or the session state — only the store holds it.
public protocol SessionTokenStoring: Sendable {
  func store(_ token: String?, for providerID: ProviderID) async
  func token(for providerID: ProviderID) async -> String?
}

/// Supplies the site credentials for the programmatic login form (transient; never persisted by
/// the adapter or stored beyond the authorize call).
public protocol CredentialsProviding: Sendable {
  func credentials() async -> (email: String, password: String)?
}

/// Anime365 auth flow (roadmap M5): open the web login, fetch `/accessToken?app=`, verify `/me`.
///
/// `/api/login` (password in query) is intentionally never used.
public struct Anime365AuthenticationAdapter: ProviderAuthentication {
  /// API client (`/api/...`): accessToken + me.
  private let client: any HTTPClient
  /// Site client (site root, no `/api` prefix): the login form lives on the site.
  private let siteClient: any HTTPClient
  /// Reads the registered API-client id live (editable in Settings without restarting).
  private let appIDProvider: @Sendable () -> String
  /// Site credentials for the login form (transient).
  private let credentials: any CredentialsProviding
  private let tokens: any SessionTokenStoring

  /// Favorites are official (`/api/series/favorites`); history/progress are not in the API.
  public static let capabilities: Set<ProviderCapability> = [
    .catalog, .search, .details, .episodes, .translations, .playback, .bookmarks,
  ]

  public init(
    client: any HTTPClient,
    siteClient: any HTTPClient,
    appIDProvider: @escaping @Sendable () -> String,
    credentials: any CredentialsProviding,
    tokens: any SessionTokenStoring
  ) {
    self.client = client
    self.siteClient = siteClient
    self.appIDProvider = appIDProvider
    self.credentials = credentials
    self.tokens = tokens
  }

  public func currentSession() async -> ProviderSessionState {
    guard let token = await tokens.token(for: .anime365), !token.isEmpty else {
      return .unauthorized(.anime365)
    }
    // Token presence without a verified profile is a stale/expired session.
    return ProviderSessionState(
      providerID: .anime365,
      status: .expired,
      capabilities: Self.capabilities)
  }

  public func authorize() async throws -> ProviderSessionState {
    guard let credentials = await credentials.credentials() else {
      throw AuthenticationError.cancelled
    }
    do {
      // Site login form (site root, NOT /api): GET the page for the CSRF token, then POST
      // email+password. The session cookie lands in the site client's cookie store and
      // authenticates the /accessToken exchange on the API client.
      let page = try await siteClient.performRawRequest(with: LoginPageRequest())
      guard let csrf = LoginPageParser.csrfToken(from: String(decoding: page, as: UTF8.self)) else {
        throw AuthenticationError.failed
      }
      _ = try await siteClient.performRawRequest(with: LoginFormRequest(
        csrf: csrf,
        email: credentials.email,
        password: credentials.password))
      let response = try await client.performRequest(
        with: AccessTokenRequest(app: appIDProvider()),
        decodingType: AccessTokenResponse.self)
      guard let token = response.data?.accessToken, !token.isEmpty else {
        throw AuthenticationError.loginRequired
      }
      await tokens.store(token, for: .anime365)
      return try await makeSession()
    } catch is CancellationError {
      throw AuthenticationError.cancelled
    } catch let error as AuthenticationError {
      throw error
    } catch {
      throw AuthenticationError.failed
    }
  }

  public func refresh() async throws -> ProviderSessionState {
    guard let token = await tokens.token(for: .anime365), !token.isEmpty else {
      return .unauthorized(.anime365)
    }
    return try await makeSession()
  }

  public func logout() async {
    await tokens.store(nil, for: .anime365)
  }

  // MARK: - Session construction

  private func makeSession() async throws -> ProviderSessionState {
    do {
      let user = try await client.performRequest(
        with: MeRequest(),
        decodingType: Envelope<User>.self).data
      return ProviderSessionState(
        providerID: .anime365,
        status: .authorized,
        profile: ProviderProfile(
          name: user.name?.trimmingCharacters(in: .whitespacesAndNewlines),
          isPremium: user.isPremium ?? false),
        capabilities: Self.capabilities)
    } catch let APIError.unauthorized {
      // Token expired — clear it so the next connect starts fresh.
      await tokens.store(nil, for: .anime365)
      return .unauthorized(.anime365)
    } catch {
      throw AuthenticationError.failed
    }
  }
}
