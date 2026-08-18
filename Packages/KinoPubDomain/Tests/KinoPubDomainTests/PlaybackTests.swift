import XCTest
@testable import KinoPubDomain

final class PlaybackFailureMessageTests: XCTestCase {
  func testMessagesAreHumanReadable() {
    // Provider-neutral mapping: 403 is left generic here; providers word it themselves.
    XCTAssertEqual(
      PlaybackFailureMessage.text(nsError: nil, statusCode: 403),
      "The video server refused the stream. Try again.")
    XCTAssertEqual(
      PlaybackFailureMessage.text(
        nsError: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet),
        statusCode: nil),
      "No internet connection. Check your connection and try again.")
    XCTAssertEqual(
      PlaybackFailureMessage.text(nsError: nil, statusCode: 503),
      "The video server is having problems. Try again later.")
    XCTAssertEqual(
      PlaybackFailureMessage.text(nsError: nil, statusCode: 404),
      "The video is no longer available on the server.")
    // Unknown failures stay readable, with the raw code kept for bug reports.
    XCTAssertEqual(
      PlaybackFailureMessage.text(
        nsError: NSError(domain: "AVFoundationErrorDomain", code: -11828),
        statusCode: nil),
      "The video couldn't be played (AVFoundationErrorDomain -11828). Try again.")
    XCTAssertEqual(
      PlaybackFailureMessage.text(nsError: nil, statusCode: nil),
      "The video couldn't be played (unknown error). Try again.")
  }
}

final class PlaybackRecordTests: XCTestCase {
  func testValidRecordRoundTrips() throws {
    let contentID = try XCTUnwrap(ContentID(provider: .anime365, integerValue: 12))
    let episodeID = try XCTUnwrap(EpisodeID(provider: .anime365, rawValue: "episode-3"))
    let translationID = try XCTUnwrap(TranslationID(provider: .anime365, integerValue: 9))
    let updatedAt = Date(timeIntervalSince1970: 1_700_000_000)
    let record = try XCTUnwrap(PlaybackRecord(
      contentID: contentID,
      episodeID: episodeID,
      translationID: translationID,
      position: 125,
      duration: 1_500,
      updatedAt: updatedAt
    ))

    let data = try JSONEncoder().encode(record)
    let decoded = try JSONDecoder().decode(PlaybackRecord.self, from: data)

    XCTAssertEqual(decoded, record)
  }

  func testRejectsInvalidProgress() throws {
    let contentID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 1))

    XCTAssertNil(PlaybackRecord(
      contentID: contentID, position: -1, duration: 100, updatedAt: Date()))
    XCTAssertNil(PlaybackRecord(
      contentID: contentID, position: 101, duration: 100, updatedAt: Date()))
    XCTAssertNil(PlaybackRecord(
      contentID: contentID, position: 1, duration: .infinity, updatedAt: Date()))
  }

  func testRejectsMixedProviders() throws {
    let contentID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 1))
    let episodeID = try XCTUnwrap(EpisodeID(provider: .anime365, integerValue: 2))
    let translationID = try XCTUnwrap(TranslationID(provider: .anime365, integerValue: 3))

    XCTAssertNil(PlaybackRecord(
      contentID: contentID,
      episodeID: episodeID,
      position: 10,
      duration: 100,
      updatedAt: Date()
    ))
    XCTAssertNil(PlaybackRecord(
      contentID: contentID,
      translationID: translationID,
      position: 10,
      duration: 100,
      updatedAt: Date()
    ))
  }

  func testDecoderRejectsInvalidPayload() throws {
    let contentID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 1))
    let valid = try XCTUnwrap(PlaybackRecord(
      contentID: contentID, position: 10, duration: 100, updatedAt: Date()))
    var object = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(valid)) as? [String: Any])
    object["duration"] = 0

    let invalid = try JSONSerialization.data(withJSONObject: object)

    XCTAssertThrowsError(try JSONDecoder().decode(PlaybackRecord.self, from: invalid))
  }
}
