import XCTest
import SwiftUI
@testable import PTVUI

@MainActor
final class PTVUITests: XCTestCase {

  // MARK: - PTVButton

  func testPTVButton_StoresConfiguration() {
    var didTap = false
    let button = PTVButton(title: "Watch", color: .green, action: { didTap = true })

    XCTAssertEqual(button.title, "Watch")
    XCTAssertEqual(button.color, .green)

    button.action()
    XCTAssertTrue(didTap)
  }

  func testButtonColor_MapsToExpectedColors() {
    XCTAssertEqual(PTVButton.ButtonColor.green.color, Color.accentColor)
    XCTAssertEqual(PTVButton.ButtonColor.red.color, Color.PTV.accentRed)
    XCTAssertEqual(PTVButton.ButtonColor.blue.color, Color.PTV.accentBlue)
    XCTAssertEqual(PTVButton.ButtonColor.gray.color, Color.PTV.selectionBackground)
    XCTAssertEqual(PTVButton.ButtonColor.green.foregroundColor, .black)
    XCTAssertEqual(PTVButton.ButtonColor.red.foregroundColor, .black)
    XCTAssertEqual(PTVButton.ButtonColor.blue.foregroundColor, .white)
    XCTAssertEqual(PTVButton.ButtonColor.gray.foregroundColor, .primary)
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
    XCTAssertNotNil(Color.PTV.accent)
    XCTAssertNotNil(Color.PTV.background)
    XCTAssertNotNil(Color.PTV.text)
    XCTAssertNotNil(Color.PTV.skeleton)
  }
}
