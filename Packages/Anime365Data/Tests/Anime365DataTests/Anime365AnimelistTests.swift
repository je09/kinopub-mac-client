import XCTest
import Foundation
import Anime365Backend
import KinoPubDomain
@testable import Anime365Data

private final class ScriptedSiteClient: HTTPClient, @unchecked Sendable {
  var page = Data(#"<script>var site={"csrf":"tok-xyz"};</script>"#.utf8)
  private(set) var bodies: [[String: String]] = []
  private(set) var paths: [String] = []

  func performRawRequest(with requestData: Endpoint) async throws -> Data {
    paths.append(requestData.path)
    if let body = requestData.bodyParameters {
      var flat: [String: String] = [:]
      for (key, value) in body {
        flat[key] = value.encodedValue
      }
      bodies.append(flat)
    }
    return page
  }

  func performRequest<T: Decodable>(with requestData: Endpoint, decodingType: T.Type) async throws -> T {
    paths.append(requestData.path)
    throw APIError.unexpected(statusCode: 0)
  }
}

final class Anime365AnimelistTests: XCTestCase {
  func testSetStatusPostsCsrfAndStatus() async throws {
    let client = ScriptedSiteClient()
    let repository = Anime365AnimelistRepository(siteClient: client)

    try await repository.setStatus(seriesID: 8868, status: .completed)

    XCTAssertEqual(client.paths, ["/", "/animelist/edit/8868"])
    XCTAssertEqual(client.bodies.first?["csrf"], "tok-xyz")
    XCTAssertEqual(client.bodies.first?["status"], "2")
  }

  func testRemoveStatusPostsSiteRemovalCode() async throws {
    let client = ScriptedSiteClient()
    let repository = Anime365AnimelistRepository(siteClient: client)

    try await repository.setStatus(seriesID: 8868, status: nil)

    XCTAssertEqual(client.bodies.first?["status"], "99")
  }

  func testParsesStatusesFromSiteCards() {
    let html = """
    <div class="m-animelist-card" data-status="1">
      <tr class="m-animelist-item" data-id="1226"></tr>
      <tr class="m-animelist-item" data-id="38235"></tr>
    </div>
    <div class="m-animelist-card" data-status="2">
      <tr class="m-animelist-item" data-id="36491"></tr>
    </div>
    <div class="m-animelist-card" data-status="0">
      <tr class="m-animelist-item" data-id="24129"></tr>
    </div>
    """
    let statuses = Anime365AnimelistRepository.parseStatuses(from: html)
    XCTAssertEqual(statuses[1226], .watching)
    XCTAssertEqual(statuses[38235], .watching)
    XCTAssertEqual(statuses[36491], .completed)
    XCTAssertEqual(statuses[24129], .planned)
    XCTAssertEqual(statuses.count, 4)
  }
}
