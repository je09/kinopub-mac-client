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
