import XCTest
import KinoPubDomain
@testable import KinoPub

@MainActor
final class MediaDetailsModelTests: XCTestCase {
  private func makeModel(
    contentID: ContentID,
    repository: any MediaDetailsRepository
  ) -> MediaDetailsModel {
    MediaDetailsModel(contentID: contentID, repository: repository, errorHandler: ErrorHandler())
  }

  func testLoadPublishesLoadedDetails() async throws {
    let contentID = try XCTUnwrap(ContentID(provider: .kinoPub, integerValue: 42))
    let details = MediaDetails(
      contentID: contentID,
      kind: MediaKind(rawType: "movie"),
      localizedTitle: "Title",
      originalTitle: "Title",
      artwork: MediaArtwork(small: nil, medium: nil, large: nil, wide: nil),
      metadata: MediaMetadata(year: 2024))
    let model = makeModel(contentID: contentID, repository: StubDetailsRepository(result: .success(details)))

    model.load()
    await waitForTerminalState(model)

    guard case .loaded(let loaded) = model.state else {
      XCTFail("Expected loaded, got \(model.state)")
      return
    }
    XCTAssertEqual(loaded, details)
  }

  func testLoadPublishesFailedOnNotFound() async throws {
    let contentID = try XCTUnwrap(ContentID(provider: .anime365, integerValue: 42))
    let model = makeModel(
      contentID: contentID,
      repository: StubDetailsRepository(result: .failure(MediaError.notFound(contentID))))

    model.load()
    await waitForTerminalState(model)

    guard case .failed = model.state else {
      XCTFail("Expected failed, got \(model.state)")
      return
    }
  }

  private func waitForTerminalState(_ model: MediaDetailsModel) async {
    var ticks = 0
    while ticks < 50 {
      switch model.state {
      case .loaded, .failed:
        return
      case .idle, .loading:
        try? await Task.sleep(for: .milliseconds(10))
        ticks += 1
      }
    }
  }
}

private struct StubDetailsRepository: MediaDetailsRepository {
  let result: Result<MediaDetails, MediaError>

  func details(for contentID: ContentID) async throws -> MediaDetails {
    switch result {
    case .success(let details): return details
    case .failure(let error): throw error
    }
  }
}
