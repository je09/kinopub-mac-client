//
//  PTVButtonColor.swift
//
//
//  Created by Kirill Kunst on 31.07.2023.
//

import Foundation
import SwiftUI

/// The semantic color palette used by PTV buttons.
///
/// Each case maps to a concrete SwiftUI `Color` from the `Color.PTV` palette
/// via the ``color`` property, keeping the visual styling in a single place.
public enum PTVButtonColor: Equatable {
  case green
  case gray
  case red
  case blue

  /// The concrete SwiftUI color backing this semantic case.
  public var color: Color {
    switch self {
    case .green:
      return Color.accentColor
    case .red:
      return Color.PTV.accentRed
    case .gray:
      return Color.PTV.selectionBackground
    case .blue:
      return Color.PTV.accentBlue
    }
  }

  /// Foreground chosen for WCAG AA contrast in both appearances.
  public var foregroundColor: Color {
    switch self {
    case .green, .red:
      return .black
    case .gray:
      return .primary
    case .blue:
      return .white
    }
  }
}
