//
//  ScreenStyle.swift
//  KinoPubUI
//
//  One shared modifier for every top-level screen's navigation chrome, so titles, background and
//  toolbar look and take up space identically across the native macOS app.
//  its own navigationTitle / display-mode / toolbar combination).
//

import AppKit
import SwiftUI

private struct WindowHeroScrollBindingKey: EnvironmentKey {
  static let defaultValue: Binding<CGFloat>? = nil
}

public extension EnvironmentValues {
  var windowHeroScrollBinding: Binding<CGFloat>? {
    get { self[WindowHeroScrollBindingKey.self] }
    set { self[WindowHeroScrollBindingKey.self] = newValue }
  }
}

public extension View {
  /// Standard top-level macOS screen chrome: title and app background.
  func kinoScreen(_ title: String) -> some View {
    modifier(KinoScreenModifier(title: title))
  }

  /// Compatibility no-op retained for existing screen call sites; macOS owns its toolbar material.
  @ViewBuilder
  func navBarBlurBackground() -> some View {
    self
  }

  /// Restores the full-height hero beneath the transparent titlebar.
  func heroNavBar() -> some View {
    ignoresSafeArea(.container, edges: .top)
      .toolbarBackground(.hidden, for: .windowToolbar)
  }

  /// Lets macOS composite the scrolling hero with NavigationSplitView's floating sidebar. A custom
  /// overlay is clipped to the detail column; the native edge effect participates in the control
  /// layer and remains continuous beneath the sidebar.
  func heroScrollEdge() -> some View {
    modifier(HeroScrollEdgeModifier())
  }

  /// Shared navigation and scroll treatment for full-bleed hero screens.
  func heroScreenChrome() -> some View {
    heroScrollEdge().heroNavBar().modifier(StableWindowToolbarModifier())
  }

  @ViewBuilder
  func kinoWindowChrome() -> some View {
    background(WindowGlassProbe())
  }

  /// Hides navigation chrome in the same transaction that presents the player, before its AppKit
  /// video surface attaches. This prevents the WindowGroup's fallback app title from flashing for
  /// one frame; standard traffic lights remain owned by the window.
  @ViewBuilder
  func cinematicPlayerChrome() -> some View {
    if #available(macOS 14.0, *) {
      navigationTitle("")
        .toolbar(.hidden, for: .windowToolbar)
        .toolbar(removing: .sidebarToggle)
    } else {
      navigationTitle("")
        .toolbar(.hidden, for: .windowToolbar)
    }
  }

  /// Shapes the context-menu "lift" preview to a rounded rectangle so a surrounding ScrollView /
  /// LazyVGrid / horizontal stack doesn't clip the lifted cell on long-press (rawtherapy technique:
  /// `.contentShape(.contextMenuPreview, …)` renders the preview in its own un-clipped layer). Apply
  /// to the same view that carries `.contextMenu`.
  @ViewBuilder
  func contextMenuPreviewShape(cornerRadius: CGFloat = 12) -> some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    self.contentShape(shape)
  }

  /// Places content on the system Liquid Glass material. Unlike a hand-built blur/material, the
  /// system effect follows the user's Clear/Tinted Liquid Glass choice and accessibility settings.
  /// Older macOS releases retain the existing material treatment.
  @ViewBuilder
  func systemGlass<S: Shape>(in shape: S) -> some View {
    // `glassEffect` only exists in the macOS 26 SDK (Xcode 26 = Swift 6.2). Compile-time gate so
    // older toolchains (e.g. CI on Xcode 16) still build.
#if compiler(>=6.2)
    if #available(macOS 26.0, *) {
      self.glassEffect(.regular, in: shape)
    } else {
      self.background(.ultraThinMaterial, in: shape)
    }
#else
    self.background(.ultraThinMaterial, in: shape)
#endif
  }

  /// Uses highly transparent Liquid Glass as a noninteractive surface behind nested controls.
  /// Actual buttons should use `GlassButtonStyle`; making this container interactive competes with
  /// the nested Button/Menu/Slider gesture handlers and can swallow their mouse-up events.
  @ViewBuilder
  func systemClearGlass<S: Shape>(in shape: S) -> some View {
#if compiler(>=6.2)
    if #available(macOS 26.0, *) {
      self.glassEffect(.clear, in: shape)
    } else {
      self.background(.ultraThinMaterial, in: shape)
    }
#else
    self.background(.ultraThinMaterial, in: shape)
#endif
  }

  /// Adds noninteractive system glass behind controls that must remain above the effect layer.
  @ViewBuilder
  func systemGlassBackground<S: Shape>(in shape: S) -> some View {
#if compiler(>=6.2)
    if #available(macOS 26.0, *) {
      self.background {
        shape
          .fill(.clear)
          .glassEffect(.regular, in: shape)
          .allowsHitTesting(false)
      }
    } else {
      self.background(.ultraThinMaterial, in: shape)
    }
#else
    self.background(.ultraThinMaterial, in: shape)
#endif
  }

  /// Wraps content in a floating capsule "island" using the system-selected glass appearance.
  func glassCapsule() -> some View {
    systemGlass(in: Capsule())
  }
}

private struct HeroScrollEdgeModifier: ViewModifier {
  @ViewBuilder
  func body(content: Content) -> some View {
#if compiler(>=6.2)
    if #available(macOS 26.0, *) {
      content.scrollEdgeEffectStyle(.soft, for: .top)
    } else {
      content
    }
#else
    content
#endif
  }
}

private struct WindowGlassProbe: NSViewRepresentable {
  func makeNSView(context: Context) -> GlassProbeView { GlassProbeView() }
  func updateNSView(_ view: GlassProbeView, context: Context) { view.configureWindow() }

  final class GlassProbeView: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      configureWindow()
      DispatchQueue.main.async { [weak self] in self?.configureWindow() }
    }

    func configureWindow() {
      guard let window else { return }
      window.styleMask.insert(.fullSizeContentView)
      window.titlebarAppearsTransparent = true
      window.toolbarStyle = .unified
      window.toolbar?.showsBaselineSeparator = false
    }
  }
}

private struct StableWindowToolbarModifier: ViewModifier {
  @ToolbarContentBuilder
  private var stableSlot: some ToolbarContent {
#if compiler(>=6.2)
    if #available(macOS 26.0, *) {
      // Removing the sidebar toggle leaves screens without actions with an empty toolbar. Tahoe
      // then falls back to the legacy sidebar geometry until another item appears. Keep a zero-width
      // detail item present without drawing a Liquid Glass background.
      ToolbarItem(placement: .secondaryAction) {
        Color.clear
          .frame(width: 1, height: 32)
          .accessibilityHidden(true)
      }
      .sharedBackgroundVisibility(.hidden)
    }
#endif
  }

  func body(content: Content) -> some View {
    content.toolbar { stableSlot }
  }
}

private struct KinoScreenModifier: ViewModifier {
  let title: String

  func body(content: Content) -> some View {
    content
      .navigationTitle(title)
      .background(Color.KinoPub.background)
      .modifier(StableWindowToolbarModifier())
  }
}
