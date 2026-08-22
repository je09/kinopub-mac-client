//
//  KinoPubProfileMapping.swift
//  KinoPubAppleClient
//
//  Render-only projections of the account/device transport models, so the Profile screens never
//  import provider transport types. The state models map through these helpers (the DTO types stay
//  inferred), keeping the Views Backend-import metric honest.
//

import Foundation
import KinoPubBackend

// MARK: - Account profile

/// Render-only account profile for the Profile screen.
struct AccountProfileDisplay: Equatable {
  var username: String
  var displayName: String
  var avatarURL: URL?
  /// "X days · <end date>" for the subscription row.
  var subscriptionSummary: String
  var registrationText: String
  var isSkeleton: Bool

  static func from(_ userData: UserData) -> AccountProfileDisplay {
    let name = (userData.profile.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let display = name.isEmpty ? userData.username : name
    let avatar = (userData.profile.avatar ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let avatarURL = (!avatar.isEmpty && (avatar.hasPrefix("https://") || avatar.hasPrefix("http://")))
      ? URL(string: avatar)
      : nil
    let remainingDays = userData.subscription.remainingDays
    let daysText = Swift.Duration.seconds(remainingDays * 86_400).formatted(
      .units(allowed: [.days], width: .wide))
    let summary = "\(daysText) · \(userData.subscription.endDateFormatted)"
    return AccountProfileDisplay(
      username: userData.username,
      displayName: display,
      avatarURL: avatarURL,
      subscriptionSummary: summary,
      registrationText: userData.registrationDateFormatted,
      isSkeleton: userData.skeleton ?? false)
  }

  static var mock: AccountProfileDisplay {
    AccountProfileDisplay(
      username: "profile",
      displayName: "Profile",
      avatarURL: nil,
      subscriptionSummary: "",
      registrationText: "",
      isSkeleton: true)
  }
}

// MARK: - Devices

/// Render-only device row for the Devices screen.
struct ManagedDeviceDisplay: Identifiable, Hashable {
  let id: Int
  let title: String?
  let hardware: String?
  let software: String?
  let lastSeen: TimeInterval?
  let isBrowser: Bool

  static func from(_ device: ManagedDevice) -> ManagedDeviceDisplay {
    ManagedDeviceDisplay(
      id: device.id,
      title: device.title,
      hardware: device.hardware,
      software: device.software,
      lastSeen: device.lastSeen,
      isBrowser: device.isBrowser ?? false)
  }
}

// MARK: - Device settings

/// Render-only device settings with the server-provided option lists; bindings drive the toggles.
struct DeviceSettingsDisplay: Equatable {
  var support4k: Bool
  var supportHevc: Bool
  var supportHdr: Bool
  var streamingType: Int
  var serverLocation: Int
  var streamingTypeOptions: [DeviceSettingOptionDisplay]
  var serverLocationOptions: [DeviceSettingOptionDisplay]
  /// Not editable here, but the save posts the whole settings object: carrying the server's current
  /// values through keeps a location/quality change from clearing TLS or the mixed (HEVC + h264)
  /// playlist that `DeviceService.syncCapabilities` turned on for AVPlayer.
  var supportSsl: Bool = true
  var mixedPlaylist: Bool = false


  /// Rebuilds the transport value for the save request (options come from the server unchanged).
  func toDTO() -> DeviceSettings {
    DeviceSettings(
      supportSsl: supportSsl,
      supportHevc: supportHevc,
      supportHdr: supportHdr,
      support4k: support4k,
      mixedPlaylist: mixedPlaylist,
      streamingType: streamingType,
      serverLocation: serverLocation,
      streamingTypeOptions: streamingTypeOptions.map { DeviceSettingOption(id: $0.id, label: $0.label) },
      serverLocationOptions: serverLocationOptions.map { DeviceSettingOption(id: $0.id, label: $0.label) })
  }
  static func from(_ settings: DeviceSettings) -> DeviceSettingsDisplay {
    DeviceSettingsDisplay(
      support4k: settings.support4k,
      supportHevc: settings.supportHevc,
      supportHdr: settings.supportHdr,
      streamingType: settings.streamingType,
      serverLocation: settings.serverLocation,
      streamingTypeOptions: settings.streamingTypeOptions.map(DeviceSettingOptionDisplay.from),
      serverLocationOptions: settings.serverLocationOptions.map(DeviceSettingOptionDisplay.from),
      supportSsl: settings.supportSsl,
      mixedPlaylist: settings.mixedPlaylist)
  }
}

struct DeviceSettingOptionDisplay: Identifiable, Hashable {
  let id: Int
  let label: String

  static func from(_ option: DeviceSettingOption) -> DeviceSettingOptionDisplay {
    DeviceSettingOptionDisplay(id: option.id, label: option.label)
  }
}
