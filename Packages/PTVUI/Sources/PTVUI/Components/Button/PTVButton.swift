//
//  PTVButton.swift
//
//
//  Created by Kirill Kunst on 31.07.2023.
//

import Foundation
import SwiftUI

/// A primary, full-width PTV button with a title and a semantic color.
///
/// The label layout is provided by ``PTVButtonTextStyle`` and the visual
/// appearance (background, corner radius, pressed/disabled states) by
/// ``PTVButtonStyle`` so styling lives in a single place.
public struct PTVButton: View {

  /// Backward-compatible alias for the button color palette.
  ///
  /// The color type was extracted into the top-level ``PTVButtonColor`` so it
  /// can be reused independently, while existing call sites referring to
  /// `PTVButton.ButtonColor` (and `.green` / `.gray` / `.red` / `.blue`) keep
  /// compiling unchanged.
  public typealias ButtonColor = PTVButtonColor

  public var title: String
  public var color: ButtonColor
  public var action: () -> Void

  public init(title: String, color: ButtonColor, action: @escaping () -> Void) {
    self.title = title
    self.action = action
    self.color = color
  }

  public var body: some View {
    Button(action: action) {
      Text(title)
        .modifier(PTVButtonTextStyle())
    }
    .buttonStyle(PTVButtonStyle(buttonColor: color))
  }
}

struct PTVButton_Previews: PreviewProvider {
  static var previews: some View {
    PTVButton(title: "Watch", color: .green, action: {

    })
  }
}
