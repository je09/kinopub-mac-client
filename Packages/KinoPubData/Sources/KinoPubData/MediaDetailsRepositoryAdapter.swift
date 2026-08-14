import Foundation
import KinoPubBackend
import KinoPubDomain

/// kino.pub adapter for the provider-neutral media-details capability.
public struct MediaDetailsRepositoryAdapter: MediaDetailsRepository {
  private let client: any HTTPClient

  public init(client: any HTTPClient) {
    self.client = client
  }

  public func details(for contentID: ContentID) async throws -> MediaDetails {
    guard contentID.provider == .kinoPub, let numericID = contentID.integerValue else {
      throw MediaError.invalidContent(contentID)
    }
    do {
      let response = try await client.performRequest(
        with: ItemDetailsRequest(id: String(numericID)),
        decodingType: SingleItemData<MediaItem>.self,
        forceRefresh: false
      )
      guard let details = KinoPubMediaMapper.mapDetails(response.item) else {
        throw MediaError.invalidContent(contentID)
      }
      return details
    } catch let error as MediaError {
      throw error
    } catch is CancellationError {
      throw MediaError.transport(.cancelled)
    } catch {
      throw MediaError.transport(.unknown)
    }
  }
}
