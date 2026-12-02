import XCTest
@testable import KinoPubBackend

final class WatchProgressTests: XCTestCase {
  func testInvalidDurationIsUnwatched() {
    for duration in [0, -100, Double.nan, .infinity, -.infinity] {
      let progress = WatchProgress(position: 120, duration: duration)
      XCTAssertNil(progress.fraction)
      XCTAssertEqual(progress.state, .unwatched)
      XCTAssertFalse(progress.isFinished)
    }
  }

  func testStartFloorAndFraction() {
    XCTAssertEqual(WatchProgress(position: 0, duration: 100).state, .unwatched)
    XCTAssertEqual(WatchProgress(position: 5, duration: 100).state, .unwatched)
    XCTAssertEqual(
      WatchProgress(position: WatchProgress.startedSeconds, duration: 100).state,
      .inProgress(0.1))
    XCTAssertEqual(WatchProgress(position: 50, duration: 100).fraction, 0.5)
  }

  func testEpisodeFinishesAtSeventyPercent() {
    XCTAssertFalse(WatchProgress(position: 69.9, duration: 100, kind: .episode).isFinished)
    XCTAssertTrue(WatchProgress(position: 70, duration: 100, kind: .episode).isFinished)
    XCTAssertEqual(
      WatchProgress(position: 70, duration: 100, kind: .episode).state,
      .finished)
  }

  func testMovieFinishesAtEightyFivePercent() {
    XCTAssertFalse(WatchProgress(position: 84.9, duration: 100, kind: .movie).isFinished)
    XCTAssertTrue(WatchProgress(position: 85, duration: 100, kind: .movie).isFinished)
    XCTAssertEqual(
      WatchProgress(position: 85, duration: 100, kind: .movie).state,
      .finished)
  }

  func testKindThresholdsRemainDistinct() {
    XCTAssertTrue(WatchProgress(position: 75, duration: 100, kind: .episode).isFinished)
    XCTAssertFalse(WatchProgress(position: 75, duration: 100, kind: .movie).isFinished)
  }

  func testFractionClampsAndFinishedIsNotResumable() {
    XCTAssertEqual(WatchProgress(position: -30, duration: 100).fraction, 0)
    XCTAssertEqual(WatchProgress(position: 150, duration: 100).fraction, 1)
    XCTAssertTrue(WatchProgress(position: 50, duration: 100).isResumable)
    XCTAssertFalse(WatchProgress(position: 90, duration: 100).isResumable)
  }
}
