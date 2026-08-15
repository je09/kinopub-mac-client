import Foundation
import Anime365Backend
import KinoPubDomain

/// Stores/clears the provider's access token (namespaced by provider + account). The token never
/// appears in logs, analytics, or the session state — only the store holds it.
public protocol SessionTokenStoring: Sendable {
  func store(_ token: String?, for providerID: ProviderID) async
  func token(for providerID: ProviderID) async -> String?
}

/// Opens the provider's web login page and resolves once the user is expected to have completed it.
public protocol WebLoginOpening: Sendable {
  func openLoginAndWait(_ url: URL) async -> Bool
}

/// Anime365 auth flow (roadmap M5): open the web login, fetch `/accessToken?app=`, verify `/me`.
///
/// `/api/login` (password in query) is intentionally never used.
public struct Anime365AuthenticationAdapter: ProviderAuthentication {
  private let client: any HTTPClient
  /// Reads the registered API-client id live (editable in Settings without restarting).
  private let appIDProvider: @Sendable () -> String
  private let loginURL: URL
  private let webLogin: any WebLoginOpening
  private let tokens: any SessionTokenStoring

  /// Anime365 has no official bookmarks/history/progress API.
  public static let capabilities: Set<ProviderCapability> = [
    .catalog, .search, .details, .episodes, .translations, .playback,
  ]

  public init(
    client: any HTTPClient,
    appIDProvider: @escaping @Sendable () -> String,
    loginURL: URL,
    webLogin: any WebLoginOpening,
    tokens: any SessionTokenStoring
  ) {
    self.client = client
    self.appIDProvider = appIDProvider
    self.loginURL = loginURL
    self.webLogin = webLogin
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
    guard await webLogin.openLoginAndWait(loginURL) else {
      throw AuthenticationError.cancelled
    }
    do {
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
