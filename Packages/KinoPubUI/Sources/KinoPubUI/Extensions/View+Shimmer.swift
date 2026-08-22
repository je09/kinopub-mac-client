//
//  View+Shimmer.swift
//  KinoPubUI
//
//  A light sweep across placeholder content, so a page waiting on its first response reads as
//  loading rather than as an empty page that failed to fill in.
//

import SwiftUI

public extension View {
  /// Sweeps a soft highlight across the view while `active`. Meant for placeholder/redacted
  /// content only — the sweep is masked to the view's own shapes, so it traces the skeleton
  /// blocks instead of painting a band over the whole layout.
  ///
  /// Honours Reduce Motion: the placeholder is then simply static.
  func shimmering(active: Bool = true) -> some View {
    modifier(ShimmerModifier(active: active))
  }
}

private struct ShimmerModifier: ViewModifier {
  let active: Bool

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme
  @State private var sweeping = false

  private let duration: TimeInterval = 1.6

  func body(content: Content) -> some View {
    if active, !reduceMotion {
      content
        .overlay { highlight.mask(content) }
        .onAppear { sweeping = true }
        .onDisappear { sweeping = false }
    } else {
      content
    }
  }

  private var highlight: some View {
    GeometryReader { proxy in
      // The band is a fraction of the width so the sweep reads as a moving glint, and it starts
      // fully off the leading edge so the first frame shows no seam.
      let band = max(proxy.size.width * 0.45, 60)
      LinearGradient(
        colors: [.clear, highlightColor, .clear],
        startPoint: .leading,
        endPoint: .trailing)
        .frame(width: band)
        .offset(x: sweeping ? proxy.size.width : -band)
        .animation(
          .linear(duration: duration).repeatForever(autoreverses: false),
          value: sweeping)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  /// The skeleton fill is near-white in light mode and near-black in dark, so the glint has to
  /// swap direction with it to stay visible.
  private var highlightColor: Color {
    colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.07)
  }
}
