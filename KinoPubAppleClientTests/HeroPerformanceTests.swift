import AppKit
import SwiftUI
import XCTest
import KinoPubUI
@testable import KinoPub

/// Performance coverage for the two full-screen hero layouts. These tests deliberately disable
/// remote media so regressions measure SwiftUI layout/compositing rather than network variability.
@available(macOS 15.0, *)
@MainActor
final class HeroPerformanceTests: XCTestCase {
  func testNativeHeroScrollDoesNotPublishWindowOffsetsPerFrame() throws {
    guard #available(macOS 26.0, *) else {
      throw XCTSkip("Native background extension is available on macOS 26+")
    }

    let state = HeroScrollPerformanceState()
    var offsetWrites = 0
    let offset = Binding<CGFloat>(
      get: { 0 },
      set: { _ in offsetWrites += 1 })
    let host = NSHostingView(rootView:
      HeroScrollPerformanceFixture(state: state)
        .environment(\.windowHeroScrollBinding, offset))
    host.frame = CGRect(x: 0, y: 0, width: 1000, height: 700)
    host.layoutSubtreeIfNeeded()

    state.position.scrollTo(y: 500)
    RunLoop.main.run(until: Date().addingTimeInterval(0.15))
    host.layoutSubtreeIfNeeded()

    XCTAssertEqual(
      offsetWrites,
      0,
      "Native hero scrolling must not invalidate window-owned legacy hero state per frame")
  }

  func testHeroScrollCompositionPerformance() {
    let options = XCTMeasureOptions()
    options.iterationCount = 5

    measure(metrics: [XCTClockMetric(), XCTMemoryMetric()], options: options) {
      autoreleasepool {
        let state = HeroScrollPerformanceState()
        let host = NSHostingView(rootView: HeroScrollPerformanceFixture(state: state))
        host.frame = CGRect(x: 0, y: 0, width: 1000, height: 700)
        host.layoutSubtreeIfNeeded()

        for y in stride(from: 0.0, through: 620.0, by: 31.0) {
          state.position.scrollTo(y: y)
          host.layoutSubtreeIfNeeded()
        }
      }
    }
  }
}

@available(macOS 15.0, *)
@MainActor
private final class HeroScrollPerformanceState: ObservableObject {
  @Published var position = ScrollPosition()
}

@available(macOS 15.0, *)
private struct HeroScrollPerformanceFixture: View {
  @ObservedObject var state: HeroScrollPerformanceState

  var body: some View {
    ScrollView {
      LazyVStack(spacing: AppleTVLayout.shelfSpacing) {
        HeroBackdrop(
          imageURL: nil,
          height: 620,
          style: .splitView
        ) {
          Text("Hero")
            .foregroundStyle(.white)
        }

        ForEach(0..<6, id: \.self) { section in
          MediaShelf(title: "Shelf \(section)") {
            ForEach(0..<8, id: \.self) { _ in
              PosterCard.placeholder(width: AppleTVLayout.posterWidth)
            }
          }
        }
      }
    }
    .scrollPosition($state.position)
    .frame(width: 1000, height: 700)
    .heroScreenChrome()
  }
}
