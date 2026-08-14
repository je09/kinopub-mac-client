import XCTest
@testable import KinoPubDomain

final class ContentIdentityTests: XCTestCase {
  func testProviderIDNormalizesCaseAndWhitespace() {
    XCTAssertEqual(ProviderID(rawValue: "  Anime365 \n"), .anime365)
    XCTAssertNil(ProviderID(rawValue: " \n "))
  }

  func testSameRawValueFromDifferentProvidersDoesNotCollide() throws {
    let kinoPub = try XCTUnwrap(ContentID(provider: .kinoPub, rawValue: "123"))
    let anime365 = try XCTUnwrap(ContentID(provider: .anime365, rawValue: "123"))

    XCTAssertNotEqual(kinoPub, anime365)
    XCTAssertEqual(Set([kinoPub, anime365]).count, 2)
  }

  func testIntegerInitializerRejectsInvalidValues() {
    XCTAssertEqual(ContentID(provider: .kinoPub, integerValue: 42)?.rawValue, "42")
    XCTAssertNil(ContentID(provider: .kinoPub, integerValue: 0))
    XCTAssertNil(ContentID(provider: .kinoPub, integerValue: -1))
  }

  func testCodableRoundTripPreservesProviderQualification() throws {
    let original = try XCTUnwrap(ContentID(provider: .anime365, rawValue: "series/8245"))

    let encoded = try JSONEncoder().encode(original)
    let decoded = try JSONDecoder().decode(ContentID.self, from: encoded)

    XCTAssertEqual(decoded, original)
    XCTAssertEqual(decoded.description, "anime365:series/8245")
  }

  func testDistinctIdentityKindsShareProviderQualification() throws {
    let episode = try XCTUnwrap(EpisodeID(provider: .anime365, integerValue: 42))
    let translation = try XCTUnwrap(TranslationID(provider: .anime365, rawValue: "voice-42"))
    let folder = try XCTUnwrap(BookmarkFolderID(provider: .kinoPub, integerValue: 3))

    XCTAssertEqual(episode.description, "anime365:42")
    XCTAssertEqual(translation.description, "anime365:voice-42")
    XCTAssertEqual(folder.description, "kino.pub:3")
  }

  func testEpisodeIDCodableRoundTrip() throws {
    let value = try XCTUnwrap(EpisodeID(provider: .anime365, rawValue: "episode-slug"))

    let data = try JSONEncoder().encode(value)
    let decoded = try JSONDecoder().decode(EpisodeID.self, from: data)

    XCTAssertEqual(decoded, value)
  }

  func testDecoderRejectsEmptyValues() {
    let emptyProvider = Data(#"{"provider":" ","rawValue":"1"}"#.utf8)
    let emptyItem = Data(#"{"provider":"kino.pub","rawValue":" "}"#.utf8)

    XCTAssertThrowsError(try JSONDecoder().decode(ContentID.self, from: emptyProvider))
    XCTAssertThrowsError(try JSONDecoder().decode(ContentID.self, from: emptyItem))
  }
}
