//
//  DeviceSettingsModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 25.06.2026.
//

import Foundation
import OSLog
import KinoPubLogging

@MainActor
final class DeviceSettingsModel: ObservableObject {
  
  private let deviceService: DeviceService
  private let errorHandler: ErrorHandler
  private var deviceId: Int?
  private var confirmationTask: Task<Void, Never>?
  
  @Published var settings: DeviceSettingsDisplay = DeviceSettingsDisplay(
    support4k: false, supportHevc: false, supportHdr: false,
    streamingType: 0, serverLocation: 0, streamingTypeOptions: [], serverLocationOptions: [])
  @Published var isLoading: Bool = false
  @Published var isSaving: Bool = false
  @Published var deviceTitle: String = ""
  /// Flips true briefly after a successful save to drive the "Saved" confirmation toast.
  @Published var didSave: Bool = false
  
  init(deviceService: DeviceService, errorHandler: ErrorHandler) {
    self.deviceService = deviceService
    self.errorHandler = errorHandler
  }
  
  func load() async {
    isLoading = true
    defer { isLoading = false }
    do {
      let device = try await deviceService.fetchCurrentDevice()
      deviceId = device.id
      deviceTitle = device.title ?? ""
      settings = DeviceSettingsDisplay.from(try await deviceService.fetchSettings(deviceId: device.id))
    } catch {
      Logger.app.debug("load device settings error: \(error)")
      errorHandler.setError(error)
    }
  }
  
  func save() async {
    guard let deviceId else { return }
    isSaving = true
    defer { isSaving = false }
    do {
      try await deviceService.updateSettings(deviceId: deviceId, settings: settings.toDTO())
      // Keep what the user chose (optimistic). We intentionally do NOT re-fetch here: the server
      // can be briefly eventually-consistent, and re-reading stale values made the toggles appear
      // to "reset" right after saving.
      confirmSaved()
    } catch {
      Logger.app.debug("save device settings error: \(error)")
      errorHandler.setError(error)
    }
  }
  
  private func confirmSaved() {
    confirmationTask?.cancel()
    didSave = true
    confirmationTask = Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(1.8))
      guard !Task.isCancelled else { return }
      self?.didSave = false
    }
  }

  isolated deinit {
    confirmationTask?.cancel()
  }
}
