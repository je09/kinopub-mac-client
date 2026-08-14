import Foundation
import KinoPubBackend
import KinoPubDomain

/// kino.pub adapter for the provider-neutral episode capability. Season/episode data is embedded
/// in the item-details response, so this reuses the details endpoint and maps its season payload.
public struct EpisodeRepositoryAdapter: EpisodeRepository {
  private let client: any HTTPClient

  public init(client: any HTTPClient) {
    self.client = client
  }

  public func episodes(for contentID: ContentID) async throws -> [MediaSeason] {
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
      return details.seasons
    } catch let error as MediaError {
      throw error
    } catch is CancellationError {
      throw MediaError.transport(.cancelled)
    } catch {
      throw MediaError.transport(.unknown)
    }
  }
}
