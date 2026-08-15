import XCTest
import KinoPubBackend
import KinoPubDomain
@testable import KinoPubData

final class WatchingRepositoryAdapterTests: XCTestCase {
  func testSerialsRouteThroughSubscribedRequest() async throws {
    let response = ArrayData<WatchingSerial>(items: [.mock(id: 1, new: 3)])
    let client = HTTPClientStub(response: response)

    let entries = try await WatchingRepositoryAdapter(client: client).serials()

    XCTAssertEqual(entries.map(\.contentID.integerValue), [1])
    XCTAssertEqual(entries.first?.newCount, 3)
    XCTAssertTrue(entries.first?.kind.isSeries == true)
    XCTAssertEqual(client.lastRequest?.path, "/v1/watching/serials")
  }

  func testMoviesRouteThroughMoviesRequest() async throws {
    let json = #"{"id":7,"type":"movie","subtype":"","title":"Movie / M","posters":{"small":"","medium":"","big":"","wide":null},"total":1,"watched":1,"new":0}"#
    let movie = try JSONDecoder().decode(WatchingSerial.self, from: Data(json.utf8))
    let response = ArrayData<WatchingSerial>(items: [movie])
    let client = HTTPClientStub(response: response)

    let entries = try await WatchingRepositoryAdapter(client: client).movies()

    XCTAssertEqual(entries.map(\.contentID.integerValue), [7])
    XCTAssertEqual(entries.first?.kind.rawValue, "movie")
    XCTAssertEqual(client.lastRequest?.path, "/v1/watching/movies")
  }
}

private final class HTTPClientStub<T: Decodable>: HTTPClient, @unchecked Sendable {
  private let response: T
  private(set) var lastRequest: (any Endpoint)?

  init(response: T) {
    self.response = response
  }

  func performRequest<U: Decodable>(
    with requestData: Endpoint,
    decodingType: U.Type,
    forceRefresh: Bool
  ) async throws -> U {
    lastRequest = requestData
    guard let response = response as? U else {
      throw APIClientError.invalidRequest("stub response type mismatch")
    }
    return response
  }

  func clearCache() {}
}
