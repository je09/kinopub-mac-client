import SwiftUI

/// Measured macOS Apple TV layout metrics at a 1220 × 720 window.
/// Shared by shelves and cards so Home stays visually coherent as it scales.
public enum AppleTVLayout {
  public static let contentInset: CGFloat = 40
  public static let shelfHeaderHeight: CGFloat = 49
  public static let shelfSpacing: CGFloat = 20
  public static let posterWidth: CGFloat = 166
  public static let heroButtonHeight: CGFloat = 38
  public static let heroContentWidth: CGFloat = 480
  public static let heroMetadataWidth: CGFloat = 300
  public static let sidebarWidth: CGFloat = 220
  public static let sidebarRowHeight: CGFloat = 24
  /// Reference-window column count. Wider windows may show more columns rather than leaving the
  /// discovery grid pinned to the left half of the screen.
  public static let browseColumnCount = 5
  public static let sidebarSelection = Color(
    red: 42.0 / 255,
    green: 44.0 / 255,
    blue: 46.0 / 255)

  public static func browseColumnCount(availableWidth: CGFloat) -> Int {
    let contentWidth = max(0, availableWidth - contentInset * 2)
    let count = Int((contentWidth + shelfSpacing) / (posterWidth + shelfSpacing))
    return max(1, count)
  }
}
