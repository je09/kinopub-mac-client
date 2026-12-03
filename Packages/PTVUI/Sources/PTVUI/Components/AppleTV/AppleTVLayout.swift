import SwiftUI
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Measured macOS Apple TV layout metrics at a 1220 × 720 window.
/// Shared by shelves and cards so Home stays visually coherent as it scales.
public enum AppleTVLayout {
  public static let contentInset: CGFloat = 40
  public static let shelfHeaderHeight: CGFloat = 49
  public static let shelfSpacing: CGFloat = 20
  public static let posterWidth: CGFloat = 166
#if os(iOS)
  public static let heroButtonHeight: CGFloat = 44
#else
  public static let heroButtonHeight: CGFloat = 38
#endif
  public static let heroContentWidth: CGFloat = 480
  public static let heroMetadataWidth: CGFloat = 300
  public static let sidebarWidth: CGFloat = 220
  public static let sidebarRowHeight: CGFloat = 24
  /// Reference-window column count. Wider windows may show more columns rather than leaving the
  /// discovery grid pinned to the left half of the screen.
  public static let browseColumnCount = 5
  /// Apple TV keeps the selected sidebar row a translucent overlay, so it reads as a light grey
  /// pill in Aqua and a near-black one in Dark Aqua instead of a black bar on a light sidebar.
#if canImport(AppKit)
  public static let sidebarSelection = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
      ? NSColor(red: 42.0 / 255, green: 44.0 / 255, blue: 46.0 / 255, alpha: 1)
      : NSColor.black.withAlphaComponent(0.08)
  })
#else
  public static let sidebarSelection = Color(uiColor: UIColor { traits in
    traits.userInterfaceStyle == .dark
      ? UIColor(red: 42.0 / 255, green: 44.0 / 255, blue: 46.0 / 255, alpha: 1)
      : UIColor.black.withAlphaComponent(0.08)
  })
#endif

  public static func browseColumnCount(availableWidth: CGFloat) -> Int {
    let contentWidth = max(0, availableWidth - contentInset * 2)
    let count = Int((contentWidth + shelfSpacing) / (posterWidth + shelfSpacing))
    return max(1, count)
  }
}
