//
//  AirPlayRouting.swift
//  PTV
//
//  AirPlay affordance for the player window: the system route picker, shown only while a receiver
//  is actually on the network (how macOS itself treats the menu-bar/TV.app picker).
//

import AVKit
import AVFoundation
import Foundation
import SwiftUI

/// Tracks whether anything can be AirPlayed to. `AVRouteDetector` costs power while detection is
/// on, so it runs only for the lifetime of the player view that owns this object.
@MainActor
final class AirPlayRouteAvailability: ObservableObject {
  @Published private(set) var hasRoutes = false

  private let detector = AVRouteDetector()
  private var observation: NSKeyValueObservation?

  init() {
#if os(iOS)
    // iOS owns route discovery inside AVRoutePickerView; observing AVRouteDetector crashes on
    // current simulators and needlessly hides the standard picker before discovery completes.
    hasRoutes = true
#else
    detector.isRouteDetectionEnabled = true
    observation = detector.observe(
      \.multipleRoutesDetected,
       options: [.initial, .new]
    ) { [weak self] detector, _ in
      let detected = detector.multipleRoutesDetected
      Task { @MainActor in self?.hasRoutes = detected }
    }
#endif
  }

  isolated deinit {
    observation = nil
#if os(macOS)
    detector.isRouteDetectionEnabled = false
#endif
  }
}

/// The standard AirPlay picker, drawn borderless and white to sit inside the player's glass capsule.
#if os(macOS)
struct AirPlayRoutePicker: NSViewRepresentable {
  func makeNSView(context: Context) -> AVRoutePickerView {
    let view = AVRoutePickerView()
    view.isRoutePickerButtonBordered = false
    view.setRoutePickerButtonColor(.white.withAlphaComponent(0.9), for: .normal)
    view.setRoutePickerButtonColor(.white, for: .active)
    view.focusRingType = .none
    return view
  }

  func updateNSView(_ view: AVRoutePickerView, context: Context) {}
}
#else
struct AirPlayRoutePicker: UIViewRepresentable {
  func makeUIView(context: Context) -> AVRoutePickerView {
    let view = AVRoutePickerView()
    view.tintColor = .white
    view.activeTintColor = .white
    return view
  }

  func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
#endif
