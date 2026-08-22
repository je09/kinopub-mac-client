//
//  DeviceAuthorizationCoordinator.swift
//  KinoPubAppleClient
//
//  Actor-owned device activation workflow with one cancellable request/poll generation.
//

import Foundation
import KinoPubBackend
import KinoPubLogging
import OSLog

nonisolated struct AuthorizationPollingClock: Sendable {
  var now: @Sendable () -> Date
  var sleep: @Sendable (_ seconds: TimeInterval) async throws -> Void

  static let continuous = AuthorizationPollingClock(
    now: Date.init,
    sleep: { try await Task.sleep(for: .seconds($0)) })

  static func disabled(at date: Date) -> AuthorizationPollingClock {
    AuthorizationPollingClock(
      now: { date },
      sleep: { _ in throw CancellationError() })
  }
}

/// Terminal device-authorization failure surfaced to the user (bounded polling restarts tried).
nonisolated enum DeviceAuthorizationError: Error, CustomStringConvertible, Sendable {
  case restartsExhausted

  var description: String {
    "The authorization code expired too many times. Please try signing in again."
  }
}

actor DeviceAuthorizationCoordinator {
  nonisolated enum State: Equatable, Sendable {
    case idle
    case requestingCode
    case awaitingApproval
    case slowingDown
    case authorized
    case expired(restarting: Bool)
    case failed
  }

  nonisolated enum Event: Sendable {
    case stateChanged(State)
    case codeReceived(VerificationResponse)
    case authorized
    case failed(Error)
  }

  private(set) var state: State = .idle

  private let authService: AuthorizationService
  private let pollingClock: AuthorizationPollingClock
  private var eventHandler: (@MainActor (Event) async -> Void)?
  private var generation = 0
  private var pollingTask: Task<Void, Never>?
  /// Expiry restarts per `requestCode()` session, bounded so polling cannot spin forever.
  private var restartCount = 0
  private let maxRestarts = 3
  private let maxPollInterval: Int = 60

  init(authService: AuthorizationService, pollingClock: AuthorizationPollingClock) {
    self.authService = authService
    self.pollingClock = pollingClock
  }

  func setEventHandler(
    _ handler: @escaping @MainActor (Event) async -> Void
  ) {
    eventHandler = handler
  }

  func requestCode() {
    restartCount = 0
    replaceGeneration()
  }

  func cancel() async {
    generation += 1
    pollingTask?.cancel()
    pollingTask = nil
    await setState(.idle)
  }

  private func replaceGeneration() {
    generation += 1
    let currentGeneration = generation
    pollingTask?.cancel()
    pollingTask = Task { [weak self] in
      await self?.run(generation: currentGeneration)
    }
  }

  private func run(generation currentGeneration: Int) async {
    await setState(.requestingCode)

    let response: VerificationResponse
    do {
      response = try await authService.fetchDeviceCode()
    } catch is CancellationError {
      return
    } catch {
      guard isCurrent(currentGeneration) else { return }
      Logger.app.debug("failed to fetch device code: \(error)")
      await fail(error)
      return
    }

    guard isCurrent(currentGeneration), !Task.isCancelled else { return }
    await setState(.awaitingApproval)
    await emit(.codeReceived(response))

    var interval = max(response.interval, 1)
    let expiresAt = pollingClock.now().addingTimeInterval(TimeInterval(response.expiresIn))

    while isCurrent(currentGeneration), !Task.isCancelled {
      if pollingClock.now() >= expiresAt {
        Logger.app.debug("device code expired; requesting a replacement")
        guard await restart() else { return }
        return
      }

      do {
        try await pollingClock.sleep(TimeInterval(interval))
        try Task.checkCancellation()
        guard isCurrent(currentGeneration) else { return }
        Logger.app.debug("request token...")
        try await authService.fetchToken(by: response)
        guard isCurrent(currentGeneration), !Task.isCancelled else { return }
        await setState(.authorized)
        await emit(.authorized)
        Logger.app.debug("token requested")
        return
      } catch is CancellationError {
        return
      } catch let error as APIClientError {
        guard isCurrent(currentGeneration) else { return }
        if error.isAuthorizationPending { continue }
        if error.shouldSlowAuthorizationPolling {
          interval = min(interval + 5, maxPollInterval)
          await setState(.slowingDown)
          Logger.app.debug("authorization poll slowed to \(interval) seconds")
          continue
        }
        if error.isActivationCodeExpired {
          Logger.app.debug("server expired device code; requesting a replacement")
          guard await restart() else { return }
          return
        }
        if error.isRetryableTransportError {
          // Transient transport failures back off.
          interval = min(interval + 5, maxPollInterval)
          Logger.app.debug("transient authorization polling error: \(error); interval \(interval)")
          continue
        }
        await fail(error)
        return
      } catch {
        guard isCurrent(currentGeneration) else { return }
        await fail(error)
        return
      }
    }
  }

  /// Bounded restart: fresh polling generation until the cap is reached, then a terminal failure.
  private func restart() async -> Bool {
    restartCount += 1
    guard restartCount < maxRestarts else {
      await fail(DeviceAuthorizationError.restartsExhausted)
      return false
    }
    await setState(.expired(restarting: true))
    replaceGeneration()
    return true
  }

  private func isCurrent(_ candidate: Int) -> Bool {
    candidate == generation
  }

  private func fail(_ error: Error) async {
    await setState(.failed)
    await emit(.failed(error))
  }

  private func emit(_ event: Event) async {
    await eventHandler?(event)
  }

  private func setState(_ newState: State) async {
    state = newState
    await emit(.stateChanged(newState))
  }
}
