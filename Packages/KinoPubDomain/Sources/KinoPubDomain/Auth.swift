import Foundation

// MARK: - Provider-scoped auth (ADR-0003 §5)

/// Status of a provider session.
public enum ProviderSessionStatus: Equatable, Sendable {
  case unauthorized
  case authorized
  case expired
}

/// Provider capabilities — what a provider session can do. Anime365, for example, has no official
/// bookmarks/history/watch-progress API, so those capabilities are absent for it.
public enum ProviderCapability: String, Hashable, Sendable, Codable {
  case catalog
  case search
  case details
  case episodes
  case translations
  case playback
  case library
  case bookmarks
  case watchProgress
}

/// Public profile of a provider account.
public struct ProviderProfile: Equatable, Sendable {
  public let name: String?
  public let isPremium: Bool

  public init(name: String?, isPremium: Bool) {
    self.name = name
    self.isPremium = isPremium
  }
}

/// Immutable snapshot of one provider's session. Never carries the access token.
public struct ProviderSessionState: Equatable, Sendable {
  public let providerID: ProviderID
  public let status: ProviderSessionStatus
  public let profile: ProviderProfile?
  public let capabilities: Set<ProviderCapability>

  public init(
    providerID: ProviderID,
    status: ProviderSessionStatus,
    profile: ProviderProfile? = nil,
    capabilities: Set<ProviderCapability> = []
  ) {
    self.providerID = providerID
    self.status = status
    self.profile = profile
    self.capabilities = capabilities
  }

  public static func unauthorized(_ providerID: ProviderID) -> ProviderSessionState {
    ProviderSessionState(providerID: providerID, status: .unauthorized)
  }
}

/// Auth failures surfaced to the app (transport details never reach Presentation).
public enum AuthenticationError: Error, Equatable, Sendable {
  case cancelled
  case loginRequired
  /// Provider-specific failure; the server message (e.g. "Wrong E-mail or password.") is carried
  /// when available.
  case failed(message: String? = nil)
}

/// The provider-scoped authentication capability (one implementation per provider).
public protocol ProviderAuthentication: Sendable {
  func currentSession() async -> ProviderSessionState
  func authorize() async throws -> ProviderSessionState
  func refresh() async throws -> ProviderSessionState
  func logout() async
}

extension AuthenticationError: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case .cancelled: return "The sign-in was cancelled."
    case .loginRequired: return "Sign in on the site to continue."
    case .failed(let message):
      return message ?? "The connection failed. Check your credentials and the App ID."
    }
  }
}
