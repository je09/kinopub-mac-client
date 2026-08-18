//
//  SettingsModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 9.08.2023.
//

import Foundation
import KinoPubLogging
import OSLog

@MainActor
final class AccountProfileState: ObservableObject {
  @Published private(set) var profile: AccountProfileDisplay = .mock

  private let userService: UserService
  private let errorHandler: ErrorHandler
  private var fetchTask: Task<Void, Never>?

  init(userService: UserService, errorHandler: ErrorHandler) {
    self.userService = userService
    self.errorHandler = errorHandler
  }

  var displayName: String {
    guard !profile.isSkeleton else { return "Profile".localized }
    return profile.displayName
  }
  var avatarURL: URL? { profile.avatarURL }

  static func displayName(profileName: String?, username: String) -> String {
    let name = profileName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return name.isEmpty ? username : name
  }

  static func avatarURL(_ avatar: String?) -> URL? {
    guard let value = avatar?.trimmingCharacters(in: .whitespacesAndNewlines),
          !value.isEmpty,
          let url = URL(string: value),
          url.scheme == "https" || url.scheme == "http"
    else { return nil }
    return url
  }

  func fetch(reportErrors: Bool = false) {
    fetchTask?.cancel()
    fetchTask = Task { @MainActor [weak self] in
      guard let self else { return }
      do {
        let userData = try await userService.fetchUserData()
        guard !Task.isCancelled else { return }
        self.profile = AccountProfileDisplay.from(userData)
      } catch is CancellationError {
        return
      } catch {
        if reportErrors { errorHandler.setError(error) }
      }
    }
  }

  func reset() {
    fetchTask?.cancel()
    profile = .mock
  }

  isolated deinit { fetchTask?.cancel() }
}

@MainActor
final class ProfileModel: ObservableObject {

  private let authState: AuthState
  /// True while the async logout (deregister device → clear session) is in flight, so the UI can
  /// disable the button and show a spinner.
  @Published var isLoggingOut: Bool = false
  /// Flips true once logout finishes, so the presenting Profile modal can dismiss itself.
  @Published var didLogout: Bool = false

  private var logoutTask: Task<Void, Never>?

  init(authState: AuthState) {
    self.authState = authState
  }
  
  func logout() {
    guard !isLoggingOut else { return }
    isLoggingOut = true
    logoutTask = Task { @MainActor [weak self] in
      guard let self else { return }
      await authState.logout()
      guard !Task.isCancelled else { return }
      isLoggingOut = false
      didLogout = true
    }
  }
  
  isolated deinit {
    logoutTask?.cancel()
  }
}

@MainActor
final class PreferencesSettingsModel: ObservableObject {
  private let preferences: any UserPreferences
  private let lifecycle: ApplicationLifecycleActions

  @Published var selectedLanguage: String
  @Published var streamQuality: StreamQuality
  @Published var experimentalFeaturesEnabled: Bool
  @Published var shouldShowRestartAlert = false

  let availableLanguages = [
    "en": "English", "ru": "Русский", "uk": "Українська", "be": "Беларуская",
    "kk": "Қазақша", "uz": "Oʻzbekcha", "hy": "Հայերեն", "az": "Azərbaycan",
    "ka": "ქართული", "lt": "Lietuvių", "lv": "Latviešu", "et": "Eesti",
    "ky": "Кыргызча", "tg": "Тоҷикӣ", "tk": "Türkmençe", "ro": "Română"
  ]

  init(preferences: any UserPreferences, lifecycle: ApplicationLifecycleActions) {
    self.preferences = preferences
    self.lifecycle = lifecycle
    selectedLanguage = preferences.selectedLanguage
    streamQuality = preferences.streamQuality
    experimentalFeaturesEnabled = preferences.experimentalFeaturesEnabled
  }

  func changeLanguage(to language: String) {
    selectedLanguage = language
    preferences.setSelectedLanguage(language)
    shouldShowRestartAlert = true
  }

  func changeStreamQuality(to quality: StreamQuality) {
    streamQuality = quality
    preferences.setStreamQuality(quality)
  }

  func setExperimentalFeaturesEnabled(_ enabled: Bool) {
    experimentalFeaturesEnabled = enabled
    preferences.setExperimentalFeaturesEnabled(enabled)
  }

  func restartApplication() { lifecycle.restart() }
}
