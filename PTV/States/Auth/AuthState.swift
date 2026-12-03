//
//  AuthState.swift
//  PTV
//

import Foundation
import KinoPubBackend
import PTVLogging
import OSLog

/// Represents the state of the user's authentication.
enum UserState {
  case unauthorized
  case authorized
}

/// A class that manages the authentication state of the user.
@MainActor
final class AuthState: ObservableObject {
  @Published var userState: UserState = .unauthorized
  @Published var shouldShowAuthentication: Bool = false
  
  private let authService: AuthorizationService
  private let accessTokenService: AccessTokenService
  private let deviceService: DeviceService
  /// Fired when the session becomes authorized (app-start restore, offline keep, or fresh
  /// activation) — used by the composition root to switch the library to that account's partition.
  private let onAuthorized: (@MainActor () async -> Void)?
  /// Fired at the end of logout — used by the composition root to clear the library partition.
  private let onLogout: (@MainActor () async -> Void)?
  
  /// Initializes the `AuthState` with the provided services.
  /// - Parameters:
  ///   - authService: The authorization service used for authentication.
  ///   - accessTokenService: The access token service used for managing access tokens.
  ///   - deviceService: Used to deregister this device from the account on logout.
  ///   - onAuthorized: Optional hook invoked whenever the session becomes authorized.
  ///   - onLogout: Optional hook invoked after local session clearing on logout.
  init(
    authService: AuthorizationService,
    accessTokenService: AccessTokenService,
    deviceService: DeviceService,
    onAuthorized: (@MainActor () async -> Void)? = nil,
    onLogout: (@MainActor () async -> Void)? = nil
  ) {
    self.authService = authService
    self.accessTokenService = accessTokenService
    self.deviceService = deviceService
    self.onAuthorized = onAuthorized
    self.onLogout = onLogout
  }
  
#if DEBUG
  func authorizeForLayoutPreview() {
    userState = .authorized
    shouldShowAuthentication = false
  }
#endif

  /// Mark the session as authorized and run the composition-root account hook (library partition
  /// switch). Used by the activation flow; startup restore/offline-keep route through `check()`.
  func activate() async {
    await onAuthorized?()
    userState = .authorized
    shouldShowAuthentication = false
  }

  /// Checks the authentication state of the user.
  func check() async {
    Logger.app.debug("Start auth state checking...")
    guard let _: AccessToken = accessTokenService.token() else {
      userState = .unauthorized
      shouldShowAuthentication = true
      Logger.app.debug("Auth state: unauthorized")
      return
    }
    
    if await refreshTokenIsValid() {
      // Switch/restore account-scoped state before publishing authorization, so no frame can render
      // a legacy or previous-account library snapshot.
      await onAuthorized?()
      userState = .authorized
      shouldShowAuthentication = false
      Logger.app.debug("Auth state: authorized")
    } else {
      userState = .unauthorized
      shouldShowAuthentication = true
      Logger.app.debug("Failed to refresh token, auth state: unauthorized")
    }
  }
  
  private func refreshTokenIsValid() async -> Bool {
    Logger.app.debug("Refreshing token...")
    do {
      try await authService.refreshToken()
      return true
    } catch {
      // We already have a stored token here. A connectivity failure (offline) must NOT drop us to the
      // activation screen — only a genuine server rejection of the token should. Otherwise an
      // already-activated device is asked to re-activate every time it's offline.
      if Self.isConnectivityError(error) {
        Logger.app.debug("Token refresh skipped (offline); keeping existing session")
        return true
      }
      return false
    }
  }
  
  /// True for a transient connectivity failure (no network) vs. the server rejecting the token.
  /// Offline requests surface as `URLError`; a rejected token decodes into a `BackendError`.
  private static func isConnectivityError(_ error: Error) -> Bool {
    if let apiError = error as? APIClientError {
      switch apiError {
      case .urlError:
        return true
      case .networkError(let underlying):
        return underlying is URLError
      default:
        return false
      }
    }
    return error is URLError
  }
  
  /// Logs out the user. Deregisters this device from the account first (while the token is still
  /// valid), then clears the local session. Device removal is best-effort — logout proceeds even if
  /// it fails (e.g. offline).
  func logout() async {
    if let id = try? await deviceService.fetchCurrentDevice().id {
      try? await deviceService.removeDevice(id: id)
    }
    authService.logout()
    userState = .unauthorized
    shouldShowAuthentication = true
    await onLogout?()
  }
}
