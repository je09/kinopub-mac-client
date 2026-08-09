import XCTest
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
}
