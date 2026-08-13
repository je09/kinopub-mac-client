//
//  KinoPubButtonStyle.swift
//
//
//  Created by Kirill Kunst on 31.07.2023.
//

import Foundation
import SwiftUI

public struct KinoPubButtonStyle: ButtonStyle {

  /// Appearance tuning constants for interactive states.
  private enum Appearance {
    static let cornerRadius: CGFloat = 6.0
    static let pressedOpacity: Double = 0.85
    static let pressedScale: CGFloat = 0.97
    static let disabledOpacity: Double = 0.5
    static let animationDuration: Double = 0.15
  }

  private var buttonColor: KinoPubButtonColor

  /// Tracks the enabled state so the style can present a disabled appearance.
  @Environment(\.isEnabled) private var isEnabled: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  public init(buttonColor: KinoPubButtonColor) {
    self.buttonColor = buttonColor
  }

  public func makeBody(configuration: Self.Configuration) -> some View {
    configuration.label
      .foregroundStyle(buttonColor.foregroundColor)
      .background(buttonColor.color)
      .clipShape(RoundedRectangle(cornerRadius: Appearance.cornerRadius))
      .contentShape(RoundedRectangle(cornerRadius: Appearance.cornerRadius))
      .opacity(opacity(isPressed: configuration.isPressed))
      .scaleEffect(configuration.isPressed ? Appearance.pressedScale : 1.0)
      .animation(
        reduceMotion ? nil : .easeInOut(duration: Appearance.animationDuration),
        value: configuration.isPressed)
  }

  /// Resolves the label opacity for the current interaction / enabled state.
  private func opacity(isPressed: Bool) -> Double {
    if !isEnabled {
      return Appearance.disabledOpacity
    }
    return isPressed ? Appearance.pressedOpacity : 1.0
  }
}
