import Foundation
import KinoPubBackend
import KinoPubDomain

/// kino.pub adapter for the provider-neutral bookmark-folder contents capability.
public struct BookmarkItemsRepositoryAdapter: BookmarkFolderItemsRepository {
  private let client: any HTTPClient

  public init(client: any HTTPClient) {
    self.client = client
  }

  public func items(in folderID: BookmarkFolderID) async throws -> [MediaSummary] {
    guard folderID.provider == .kinoPub, let numericID = folderID.integerValue else {
      throw MediaError.transport(.unknown)
    }
    do {
      let response = try await client.performRequest(
        with: BookmarkItemsRequest(id: String(numericID)),
        decodingType: ArrayData<MediaItem>.self,
        forceRefresh: false
      )
      return response.items.compactMap(MediaSummaryMapper.map)
    } catch is CancellationError {
      throw MediaError.transport(.cancelled)
    } catch {
      throw MediaError.transport(.unknown)
    }
  }
}
