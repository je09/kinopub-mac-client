//
//  AuthModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 27.07.2023.
//

import Foundation
import SwiftUI
import KinoPubBackend
import KinoPubLogging
import OSLog

@MainActor
final class AuthModel: ObservableObject {

  private let authState: AuthState
  private let errorHandler: ErrorHandler
  private let coordinator: DeviceAuthorizationCoordinator
  private let platform: AuthorizationPlatformServices

  @Published var deviceCode: String = ""
  @Published var close: Bool = false
  /// The page the user opens to enter the code (shown as a hint, e.g. "kino.pub/device").
  @Published var verificationURL: String = ""
  @Published private(set) var phase: DeviceAuthorizationCoordinator.State = .idle

  private var tempVerificationResponse: VerificationResponse?

  init(
    authService: AuthorizationService,
    authState: AuthState,
    errorHandler: ErrorHandler,
    platform: AuthorizationPlatformServices,
    pollingClock: AuthorizationPollingClock
  ) {
    self.authState = authState
    self.errorHandler = errorHandler
    self.platform = platform
    self.coordinator = DeviceAuthorizationCoordinator(
      authService: authService,
      pollingClock: pollingClock)
  }

  deinit {
    let coordinator = coordinator
    Task { await coordinator.cancel() }
  }

  func fetchDeviceCode() {
    Logger.app.debug("Fetch device code...")
    errorHandler.reset()
    let coordinator = coordinator
    Task { [weak self] in
      await coordinator.setEventHandler { [weak self] event in
        await self?.handle(event)
      }
      await coordinator.requestCode()
    }
  }

  func cancelPolling() {
    Task { await coordinator.cancel() }
  }

  func copyCode() {
    guard !deviceCode.isEmpty else { return }
    platform.copyText(deviceCode)
  }

  /// Human-friendly activation page (host + path, without the scheme), e.g. "kino.pub/device".
  var activationDisplayURL: String {
    guard let url = URL(string: verificationURL), let host = url.host else { return verificationURL }
    let path = url.path
    return path.isEmpty || path == "/" ? host : host + path
  }

  func openActivationURL() {
    guard let urlString = tempVerificationResponse?.verificationUri,
          let url = URL(string: urlString)
    else { return }

    Logger.app.debug("open activation url: \(url)")
    platform.openURL(url)
  }

  private func handle(_ event: DeviceAuthorizationCoordinator.Event) async {
    switch event {
    case .stateChanged(let state):
      phase = state
    case .codeReceived(let response):
      deviceCode = response.userCode
      verificationURL = response.verificationUri
      tempVerificationResponse = response
      Logger.app.debug("receive device code: \(response.userCode)")
    case .authorized:
      await authState.activate()
      errorHandler.reset()
    case .failed(let error):
      Logger.app.debug("authorization failed: \(error)")
      errorHandler.setError(error)
    }
  }
}
