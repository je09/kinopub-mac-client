//
//  OfflineViews.swift
//  KinoPubUI
//
//  Offline-mode UI: a slim status banner and a "needs connection" placeholder. Strings are passed
//  in by the app (so this stays decoupled from app localization).
//

import SwiftUI

/// A slim, calm status bar shown at the top of the app while offline (or briefly when reconnected).
public struct OfflineBanner: View {

  public enum Tone {
    case warning
    case success

    var color: Color {
      switch self {
      case .warning: return Color.orange
      case .success: return Color.accentColor
      }
    }

    var icon: String {
      switch self {
      case .warning: return "wifi.slash"
      case .success: return "wifi"
      }
    }
  }

  private let tone: Tone
  private let title: String

  public init(tone: Tone, title: String) {
    self.tone = tone
    self.title = title
  }

  public var body: some View {
    HStack(spacing: 8) {
      Image(systemName: tone.icon)
      Text(title)
        .font(.subheadline.weight(.semibold))
      Spacer(minLength: 0)
    }
    .foregroundStyle(Color.primary)
    .padding(.horizontal, 16)
    .padding(.vertical, 9)
    .frame(maxWidth: .infinity)
    .background(tone.color.opacity(0.18))
    .overlay(alignment: .bottom) {
      Rectangle().fill(tone.color).frame(height: 1)
    }
  }
}

/// Placeholder shown in a network-only section while offline, with a button to jump to Downloads.
public struct OfflineUnavailableView: View {

  private let title: String
  private let message: String
  private let actionTitle: String
  private let action: () -> Void

  public init(title: String, message: String, actionTitle: String, action: @escaping () -> Void) {
    self.title = title
    self.message = message
    self.actionTitle = actionTitle
    self.action = action
  }

  public var body: some View {
    VStack(spacing: 14) {
      Image(systemName: "wifi.slash")
        .font(.largeTitle.weight(.light))
        .foregroundStyle(Color.KinoPub.subtitle)
        .accessibilityHidden(true)
      Text(title)
        .font(.headline)
        .foregroundStyle(Color.KinoPub.text)
        .multilineTextAlignment(.center)
      Text(message)
        .font(.subheadline)
        .foregroundStyle(Color.KinoPub.subtitle)
        .multilineTextAlignment(.center)
      Button(actionTitle, action: action)
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .padding(.top, 4)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding(40)
    .background(Color.KinoPub.background)
  }
}
