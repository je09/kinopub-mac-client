import XCTest
import SwiftUI
@testable import KinoPubUI

@MainActor
final class KinoPubUITests: XCTestCase {

  // MARK: - KinoPubButton

  func testKinoPubButton_StoresConfiguration() {
    var didTap = false
    let button = KinoPubButton(title: "Watch", color: .green, action: { didTap = true })

    XCTAssertEqual(button.title, "Watch")
    XCTAssertEqual(button.color, .green)

    button.action()
    XCTAssertTrue(didTap)
  }

  func testButtonColor_MapsToExpectedColors() {
    XCTAssertEqual(KinoPubButton.ButtonColor.green.color, Color.accentColor)
    XCTAssertEqual(KinoPubButton.ButtonColor.red.color, Color.KinoPub.accentRed)
    XCTAssertEqual(KinoPubButton.ButtonColor.blue.color, Color.KinoPub.accentBlue)
    XCTAssertEqual(KinoPubButton.ButtonColor.gray.color, Color.KinoPub.selectionBackground)
    XCTAssertEqual(KinoPubButton.ButtonColor.green.foregroundColor, .black)
    XCTAssertEqual(KinoPubButton.ButtonColor.red.foregroundColor, .black)
    XCTAssertEqual(KinoPubButton.ButtonColor.blue.foregroundColor, .white)
    XCTAssertEqual(KinoPubButton.ButtonColor.gray.foregroundColor, .primary)
  }

  // MARK: - Double formatting

  func testScoreFormatted_RoundsToOneDecimal() {
    let separator = Locale.current.decimalSeparator ?? "."
    XCTAssertEqual((8.0).scoreFormatted, "8\(separator)0")
    XCTAssertEqual((7.34).scoreFormatted, "7\(separator)3")
    XCTAssertEqual((8.16).scoreFormatted, "8\(separator)2")
    XCTAssertEqual((0.0).scoreFormatted, "0\(separator)0")
  }

  @MainActor
  func testImageLoaderEnvironmentDefaultsToNetworkDisabled() async throws {
    let loader = EnvironmentValues().kinoImageLoader
    let url = try XCTUnwrap(URL(string: "https://production.invalid/image.jpg"))

    XCTAssertNil(loader.cachedImage(for: url))
    let loaded = await loader.image(for: url)
    XCTAssertNil(loaded)
  }

  @MainActor
  func testRemoteVideoPlaybackDefaultsToDisabled() {
    XCTAssertFalse(EnvironmentValues().kinoRemoteVideoPlaybackEnabled)
  }

  // MARK: - Color palette

  func testColorPalette_IsAccessible() {
    // Ensure the asset-backed colors resolve from the package bundle without crashing.
    XCTAssertNotNil(Color.KinoPub.accent)
    XCTAssertNotNil(Color.KinoPub.background)
    XCTAssertNotNil(Color.KinoPub.text)
    XCTAssertNotNil(Color.KinoPub.skeleton)
  }
}
