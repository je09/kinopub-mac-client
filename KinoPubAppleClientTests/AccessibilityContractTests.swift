import AppKit
import SwiftUI
import XCTest
import KinoPubUI
@testable import KinoPub

@MainActor
final class AccessibilityContractTests: XCTestCase {
  func testScreenStateIdentifiersAreStableAndUnique() {
    let identifiers = [
      AccessibilityID.authScreen,
      AccessibilityID.authLoading,
      AccessibilityID.authCode,
      AccessibilityID.authActivation,
      AccessibilityID.authStatus,
      AccessibilityID.homeScreen,
      AccessibilityID.homeLoading,
      AccessibilityID.detailScreen,
      AccessibilityID.bookmarkPicker,
      AccessibilityID.searchScreen,
      AccessibilityID.searchDiscovery,
      AccessibilityID.searchLiveResults,
      AccessibilityID.searchCommittedResults,
      AccessibilityID.searchPartialFailure,
      AccessibilityID.playerError
    ]
    
    XCTAssertEqual(Set(identifiers).count, identifiers.count)
    XCTAssertEqual(AccessibilityID.authScreen, "auth.screen")
    XCTAssertEqual(AccessibilityID.homeScreen, "home.screen")
    XCTAssertEqual(AccessibilityID.detailScreen, "detail.screen")
    XCTAssertEqual(AccessibilityID.searchScreen, "search.screen")
    XCTAssertEqual(AccessibilityID.playerError, "player.error")
  }

  func testAppearancePaletteSnapshots() throws {
    let light = try snapshot(appearance: .aqua, colorScheme: .light)
    let dark = try snapshot(appearance: .darkAqua, colorScheme: .dark)
    let highContrastLight = try snapshot(
      appearance: .accessibilityHighContrastAqua,
      colorScheme: .light)
    let highContrastDark = try snapshot(
      appearance: .accessibilityHighContrastDarkAqua,
      colorScheme: .dark)

    assert(light.background, equals: [1, 1, 1])
    assert(light.selection, equals: [238.0 / 255, 238.0 / 255, 238.0 / 255])
    assert(dark.background, equals: [28.0 / 255, 32.0 / 255, 43.0 / 255])
    assert(dark.selection, equals: [57.0 / 255, 57.0 / 255, 57.0 / 255])
    XCTAssertGreaterThanOrEqual(light.textContrast, 4.5)
    XCTAssertGreaterThanOrEqual(dark.textContrast, 4.5)
    XCTAssertGreaterThanOrEqual(highContrastLight.textContrast, light.textContrast)
    XCTAssertGreaterThanOrEqual(highContrastDark.textContrast, dark.textContrast)
  }

  func testRepresentativeStateRendersAppearanceAndTextSizeVariants() throws {
    let variants: [(NSAppearance.Name, ColorScheme, DynamicTypeSize, Locale)] = [
      (.aqua, .light, .large, Locale(identifier: "en")),
      (.darkAqua, .dark, .large, Locale(identifier: "ru")),
      (.accessibilityHighContrastAqua, .light, .accessibility3, Locale(identifier: "en")),
      (.accessibilityHighContrastDarkAqua, .dark, .accessibility5, Locale(identifier: "ru"))
    ]

    for (appearance, colorScheme, typeSize, locale) in variants {
      let root = EmptyStateView(
        systemImage: "wifi.slash",
        title: "Для этого раздела требуется подключение",
        message: "Подключитесь к сети или откройте загрузки, чтобы посмотреть сохранённые видео.",
        actionTitle: "Открыть загрузки",
        action: {})
        .environment(\.colorScheme, colorScheme)
        .environment(\.dynamicTypeSize, typeSize)
        .environment(\.locale, locale)
      let host = NSHostingView(rootView: root)
      host.appearance = try XCTUnwrap(NSAppearance(named: appearance))
      host.frame = CGRect(origin: .zero, size: WindowMetrics.minimum)
      host.layoutSubtreeIfNeeded()

      let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      XCTAssertGreaterThan(bitmap.pixelsWide, 0)
      XCTAssertGreaterThan(bitmap.pixelsHigh, 0)
    }
  }

  func testAccentForegroundsPreserveContrast() throws {
    for accent in AppAccent.allCases where accent != .system {
      let background = try renderedComponents(
        accent.color,
        appearance: .aqua,
        colorScheme: .light)
      let foreground = try renderedComponents(
        accent.foregroundColor,
        appearance: .aqua,
        colorScheme: .light)
      XCTAssertGreaterThanOrEqual(
        contrast(foreground, background),
        4.5,
        "Insufficient selected-label contrast for \(accent.rawValue)")
    }
  }

  func testWindowHeroStopsAtTitlebarBoundary() {
    XCTAssertTrue(WindowHeroPolicy.isVisible(minY: 0, height: 620))
    XCTAssertTrue(WindowHeroPolicy.isVisible(minY: -539, height: 620))
    XCTAssertFalse(WindowHeroPolicy.isVisible(minY: -540, height: 620))
    XCTAssertFalse(WindowHeroPolicy.isVisible(minY: -600, height: 552))
  }

  func testAdaptiveLayoutContracts() {
    XCTAssertLessThan(SearchLayout.minimumWidth, SearchLayout.idealWidth)
    XCTAssertLessThan(SearchLayout.idealWidth, SearchLayout.maximumWidth)
    XCTAssertLessThan(WindowMetrics.minimum.width, WindowMetrics.preferred.width)
    XCTAssertLessThan(WindowMetrics.minimum.height, WindowMetrics.preferred.height)
    XCTAssertGreaterThanOrEqual(WindowMetrics.minimum.width, 900)
    XCTAssertGreaterThanOrEqual(WindowMetrics.minimum.height, 600)
  }

  private func snapshot(
    appearance name: NSAppearance.Name,
    colorScheme: ColorScheme
  ) throws -> PaletteSnapshot {
    let background = try renderedComponents(
      Color.KinoPub.background,
      appearance: name,
      colorScheme: colorScheme)
    let selection = try renderedComponents(
      Color.KinoPub.selectionBackground,
      appearance: name,
      colorScheme: colorScheme)
    let text = try renderedComponents(
      Color.KinoPub.text,
      appearance: name,
      colorScheme: colorScheme)
    return PaletteSnapshot(
      background: background,
      selection: selection,
      textContrast: contrast(text, background))
  }

  private func renderedComponents(
    _ color: Color,
    appearance name: NSAppearance.Name,
    colorScheme: ColorScheme
  ) throws -> [CGFloat] {
    let view = NSHostingView(rootView: color.environment(\.colorScheme, colorScheme))
    view.appearance = try XCTUnwrap(NSAppearance(named: name))
    view.frame = CGRect(x: 0, y: 0, width: 2, height: 2)
    view.layoutSubtreeIfNeeded()
    let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let resolved = try XCTUnwrap(bitmap.colorAt(x: 1, y: 1)?.usingColorSpace(.sRGB))
    return [resolved.redComponent, resolved.greenComponent, resolved.blueComponent]
  }

  private func assert(
    _ actual: [CGFloat],
    equals expected: [CGFloat],
    accuracy: CGFloat = 0.01
  ) {
    for (actual, expected) in zip(actual, expected) {
      XCTAssertEqual(actual, expected, accuracy: accuracy)
    }
  }

  private func contrast(_ foreground: [CGFloat], _ background: [CGFloat]) -> CGFloat {
    let lighter = max(luminance(foreground), luminance(background))
    let darker = min(luminance(foreground), luminance(background))
    return (lighter + 0.05) / (darker + 0.05)
  }

  private func luminance(_ components: [CGFloat]) -> CGFloat {
    let linear = components.map { component in
      component <= 0.03928
        ? component / 12.92
        : pow((component + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
  }
}

private struct PaletteSnapshot {
  let background: [CGFloat]
  let selection: [CGFloat]
  let textContrast: CGFloat
}
