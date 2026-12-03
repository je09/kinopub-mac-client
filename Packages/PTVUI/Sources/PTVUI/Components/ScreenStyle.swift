//
//  ScreenStyle.swift
//  PTVUI
//
//  One shared modifier for every top-level screen's navigation chrome, so titles, background and
//  toolbar look and take up space identically across the native macOS app.
//  its own navigationTitle / display-mode / toolbar combination).
//

import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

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

  /// Restores the full-height hero beneath the transparent titlebar.
  @ViewBuilder
  func heroNavBar() -> some View {
#if os(macOS)
    ignoresSafeArea(.container, edges: .top)
      .toolbarBackground(.hidden, for: .windowToolbar)
#else
    ignoresSafeArea(.container, edges: .top)
      .toolbar(.hidden, for: .navigationBar)
#endif
  }

  /// Lets macOS composite the scrolling hero with NavigationSplitView's floating sidebar. A custom
  /// overlay is clipped to the detail column; the native edge effect participates in the control
  /// layer and remains continuous beneath the sidebar.
  func heroScrollEdge() -> some View {
    modifier(HeroScrollEdgeModifier())
  }

  /// Shared navigation and scroll treatment for full-bleed hero screens.
  @ViewBuilder
  func heroScreenChrome() -> some View {
#if os(iOS) && compiler(>=6.2)
    if #available(iOS 26.0, *) {
      heroScrollEdge()
        .scrollEdgeEffectHidden(for: .top)
        .heroNavBar()
        .modifier(StableWindowToolbarModifier())
    } else {
      heroScrollEdge().heroNavBar().modifier(StableWindowToolbarModifier())
    }
#else
    heroScrollEdge().heroNavBar().modifier(StableWindowToolbarModifier())
#endif
  }

  @ViewBuilder
  func kinoWindowChrome() -> some View {
#if os(macOS)
    background(WindowGlassProbe())
#else
    self
#endif
  }

  /// Hides navigation chrome in the same transaction that presents the player, before its AppKit
  /// video surface attaches. This prevents the WindowGroup's fallback app title from flashing for
  /// one frame; standard traffic lights remain owned by the window.
  @ViewBuilder
  func cinematicPlayerChrome() -> some View {
#if os(macOS)
    navigationTitle("")
      .toolbar(.hidden, for: .windowToolbar)
      .toolbar(removing: .sidebarToggle)
#else
    navigationTitle("")
      .toolbar(.hidden, for: .navigationBar)
#endif
  }

  /// Places content on the system Liquid Glass material. Unlike a hand-built blur/material, the
  /// system effect follows the user's Clear/Tinted Liquid Glass choice and accessibility settings.
  /// Older macOS releases retain the existing material treatment.
  @ViewBuilder
  func systemGlass<S: Shape>(in shape: S) -> some View {
    // `glassEffect` only exists in the macOS 26 SDK (Xcode 26 = Swift 6.2). Compile-time gate so
    // older toolchains (e.g. CI on Xcode 16) still build.
#if compiler(>=6.2)
    if #available(macOS 26.0, iOS 26.0, *) {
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
    if #available(macOS 26.0, iOS 26.0, *) {
      self.glassEffect(.clear, in: shape)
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
    if #available(macOS 26.0, iOS 26.0, *) {
      content.scrollEdgeEffectStyle(.soft, for: .top)
    } else {
      content
    }
#else
    content
#endif
  }
}

#if os(macOS)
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
#endif

private struct StableWindowToolbarModifier: ViewModifier {
#if compiler(>=6.2) && os(macOS)
  @ToolbarContentBuilder
  private var stableSlot: some ToolbarContent {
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
  }
#endif

  func body(content: Content) -> some View {
#if compiler(>=6.2) && os(macOS)
    content.toolbar { stableSlot }
#else
    content
#endif
  }
}

private struct KinoScreenModifier: ViewModifier {
  let title: String

  @ViewBuilder
  func body(content: Content) -> some View {
#if os(iOS)
    content
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbarBackground(Color.PTV.background, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
      .toolbarColorScheme(.dark, for: .navigationBar)
      .background(Color.PTV.background)
#else
    content
      .navigationTitle(title)
      .background(Color.PTV.background)
      .modifier(StableWindowToolbarModifier())
#endif
  }
}
