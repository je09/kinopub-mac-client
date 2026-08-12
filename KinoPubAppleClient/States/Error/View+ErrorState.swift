//
//  View+ErrorState.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 6.08.2023.
//

import Foundation
import SwiftUI
import KinoPubUI

/// Extension for the View protocol to handle error states.
extension View {
  
  /// Displays a popup with an error message when the error state is true.
  /// - Parameter state: A binding to the error state.
  /// - Returns: A modified view with error handling.
  func handleError(state: Binding<ErrorHandler.State>) -> some View {
    modifier(ErrorStateModifier(state: state))
  }
}

private struct ErrorStateModifier: ViewModifier {
  @Binding var state: ErrorHandler.State
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content
      .overlay(alignment: .bottom) {
        if state.showError {
          ToastContentView(message: .error(state.error ?? ""))
            .padding()
            .transition(
              reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            .onTapGesture { state.showError = false }
            .task(id: state.error) {
              try? await Task.sleep(for: .seconds(5))
              guard !Task.isCancelled else { return }
              state.showError = false
            }
        }
      }
      .animation(reduceMotion ? nil : .spring(), value: state.showError)
  }
}
