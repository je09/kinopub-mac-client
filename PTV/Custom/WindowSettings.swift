//
//  WindowSettings.swift
//  PTV
//

import Foundation
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif
import SwiftUI
import PTVUI

enum AppAccent: String, CaseIterable, Identifiable {
  case system, kinoPub, blue, purple, pink, orange, green
  
  var id: String { rawValue }
  
  var title: String {
    switch self {
    case .system: return "System"
    case .kinoPub: return "pTV Red"
    case .blue: return "Blue"
    case .purple: return "Purple"
    case .pink: return "Pink"
    case .orange: return "Orange"
    case .green: return "Green"
    }
  }
  
  var color: Color {
    switch self {
    case .system:
#if canImport(AppKit)
      return Color(nsColor: .controlAccentColor)
#else
      return Color(uiColor: .tintColor)
#endif
    case .kinoPub: return Color.PTV.accent
    case .blue: return .blue
    case .purple: return .purple
    case .pink: return .pink
    case .orange: return .orange
    case .green: return .green
    }
  }

  var foregroundColor: Color {
#if canImport(AppKit)
    self == .system ? Color(nsColor: .selectedControlTextColor) : .black
#else
    self == .system ? .primary : .black
#endif
  }
}

enum SidebarAppearance: String, CaseIterable, Identifiable {
  case system, tinted, solid
  
  var id: String { rawValue }
  var title: String {
    switch self {
    case .system: return "System"
    case .tinted: return "Tinted"
    case .solid: return "Solid"
    }
  }
}

enum SidebarIconStyle: String, CaseIterable, Identifiable {
  case monochrome, accent, colorful
  
  var id: String { rawValue }
  var title: String {
    switch self {
    case .monochrome: return "Monochrome"
    case .accent: return "Accent color"
    case .colorful: return "Colorful"
    }
  }
}

enum SidebarDensity: String, CaseIterable, Identifiable {
  case compact, comfortable, spacious
  
  var id: String { rawValue }
  var title: String {
    switch self {
    case .compact: return "Compact"
    case .comfortable: return "Comfortable"
    case .spacious: return "Spacious"
    }
  }
  
  var rowHeight: CGFloat {
    switch self {
    case .compact: return 22
    case .comfortable: return AppleTVLayout.sidebarRowHeight
    case .spacious: return 30
    }
  }
  
  var idealWidth: CGFloat {
    switch self {
    case .compact: return 200
    case .comfortable: return AppleTVLayout.sidebarWidth
    case .spacious: return 250
    }
  }
}

protocol AppearanceSettingsPersisting: AnyObject {
  func string(forKey key: String) -> String?
  func bool(forKey key: String) -> Bool?
  func set(_ value: String, forKey key: String)
  func set(_ value: Bool, forKey key: String)
}

final class UserDefaultsAppearanceSettingsPersistence: AppearanceSettingsPersisting {
  private let defaults: UserDefaults

  init(defaults: UserDefaults) { self.defaults = defaults }
  func string(forKey key: String) -> String? { defaults.string(forKey: key) }
  func bool(forKey key: String) -> Bool? { defaults.object(forKey: key) as? Bool }
  func set(_ value: String, forKey key: String) { defaults.set(value, forKey: key) }
  func set(_ value: Bool, forKey key: String) { defaults.set(value, forKey: key) }
}

final class InMemoryAppearanceSettingsPersistence: AppearanceSettingsPersisting {
  private var values: [String: Any] = [:]

  func string(forKey key: String) -> String? { values[key] as? String }
  func bool(forKey key: String) -> Bool? { values[key] as? Bool }
  func set(_ value: String, forKey key: String) { values[key] = value }
  func set(_ value: Bool, forKey key: String) { values[key] = value }
}

final class AppearanceSettings: ObservableObject {
  private enum Key {
    static let accent = "appearance.accent"
    static let sidebarAppearance = "appearance.sidebarStyle"
    static let sidebarIcons = "appearance.sidebarIcons"
    static let sidebarDensity = "appearance.sidebarDensity"
    static let sectionHeaders = "appearance.sidebarSectionHeaders"
  }
  
  @Published var accent: AppAccent {
    didSet { persistence.set(accent.rawValue, forKey: Key.accent) }
  }
  @Published var sidebarAppearance: SidebarAppearance {
    didSet { persistence.set(sidebarAppearance.rawValue, forKey: Key.sidebarAppearance) }
  }
  @Published var sidebarIcons: SidebarIconStyle {
    didSet { persistence.set(sidebarIcons.rawValue, forKey: Key.sidebarIcons) }
  }
  @Published var sidebarDensity: SidebarDensity {
    didSet { persistence.set(sidebarDensity.rawValue, forKey: Key.sidebarDensity) }
  }
  @Published var showsSectionHeaders: Bool {
    didSet { persistence.set(showsSectionHeaders, forKey: Key.sectionHeaders) }
  }
  
  private let persistence: any AppearanceSettingsPersisting
  
  init(persistence: any AppearanceSettingsPersisting) {
    self.persistence = persistence
    accent = AppAccent(rawValue: persistence.string(forKey: Key.accent) ?? "") ?? .system
    sidebarAppearance =
    SidebarAppearance(
      rawValue: persistence.string(forKey: Key.sidebarAppearance) ?? ""
    ) ?? .system
    sidebarIcons = SidebarIconStyle(rawValue: persistence.string(forKey: Key.sidebarIcons) ?? "") ?? .accent
    sidebarDensity =
    SidebarDensity(
      rawValue: persistence.string(forKey: Key.sidebarDensity) ?? ""
    ) ?? .comfortable
    showsSectionHeaders = persistence.bool(forKey: Key.sectionHeaders) ?? true
  }
  
  func reset() {
    accent = .system
    sidebarAppearance = .system
    sidebarIcons = .accent
    sidebarDensity = .comfortable
    showsSectionHeaders = true
  }
}

/// App-owned window preferences with persistence and AppKit effects supplied by the composition root.
@MainActor
final class WindowSettings: ObservableObject {
  private static let alwaysOnTopKey = "alwaysOnTop"

  @Published var alwaysOnTop: Bool {
    didSet {
      persistence.set(alwaysOnTop, forKey: Self.alwaysOnTopKey)
      updateWindowLevel()
    }
  }

  private let persistence: any AppearanceSettingsPersisting
  private let windowLevel: WindowLevelActions

  init(
    persistence: any AppearanceSettingsPersisting,
    windowLevel: WindowLevelActions
  ) {
    self.persistence = persistence
    self.windowLevel = windowLevel
    alwaysOnTop = persistence.bool(forKey: Self.alwaysOnTopKey) ?? false
  }

  func updateWindowLevel() {
    windowLevel.apply(alwaysOnTop)
  }
}
