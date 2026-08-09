//
//  SettingsModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 9.08.2023.
//

import Foundation
import KinoPubBackend
import KinoPubLogging
import OSLog

@MainActor
class ProfileModel: ObservableObject {
  
  private let userService: UserService
  private let errorHandler: ErrorHandler
  private let authState: AuthState
  private let preferences: any UserPreferences
  private let lifecycle: ApplicationLifecycleActions
  
  @Published public var userData: UserData = UserData.mock()
  @Published var selectedLanguage: String
  @Published var streamQuality: StreamQuality
  @Published var shouldShowExitAlert: Bool = false
  /// True while the async logout (deregister device → clear session) is in flight, so the UI can
  /// disable the button and show a spinner.
  @Published var isLoggingOut: Bool = false
  /// Flips true once logout finishes, so the presenting Profile modal can dismiss itself.
  @Published var didLogout: Bool = false
  
  let availableLanguages = [
    "en": "English",
    "ru": "Русский",
    "uk": "Українська",
    "be": "Беларуская",
    "kk": "Қазақша",
    "uz": "Oʻzbekcha",
    "hy": "Հայերեն",
    "az": "Azərbaycan",
    "ka": "ქართული",
    "lt": "Lietuvių",
    "lv": "Latviešu",
    "et": "Eesti",
    "ky": "Кыргызча",
    "tg": "Тоҷикӣ",
    "tk": "Türkmençe",
    "ro": "Română",
  ]
  
  init(
    userService: UserService,
    errorHandler: ErrorHandler,
    authState: AuthState,
    preferences: any UserPreferences,
    lifecycle: ApplicationLifecycleActions
  ) {
    self.userService = userService
    self.errorHandler = errorHandler
    self.authState = authState
    self.preferences = preferences
    self.lifecycle = lifecycle
    self.selectedLanguage = preferences.selectedLanguage
    self.streamQuality = preferences.streamQuality
  }
  func fetch() {
    Task {
      do {
        self.userData = try await userService.fetchUserData()
      } catch {
        errorHandler.setError(error)
      }
    }
  }
  
  func logout() {
    guard !isLoggingOut else { return }
    isLoggingOut = true
    Task {
      await authState.logout()
      isLoggingOut = false
      didLogout = true
    }
  }
  
  func changeLanguage(to language: String) {
    selectedLanguage = language
    preferences.setSelectedLanguage(language)
    shouldShowExitAlert = true
  }

  func changeStreamQuality(to quality: StreamQuality) {
    streamQuality = quality
    preferences.setStreamQuality(quality)
  }

  func restartApplication() {
    lifecycle.restart()
  }
}
