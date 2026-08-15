import Foundation
import Anime365Backend
import KinoPubDomain

/// Anime365 episodes: `/episodes?seriesId=` grouped into a single season (the API does not expose
/// season numbers; `episodeFull` carries the SxxEyy marker when present).
public struct Anime365EpisodeAdapter: EpisodeRepository {
  private let client: any HTTPClient

  public init(client: any HTTPClient) {
    self.client = client
  }

  public func episodes(for contentID: ContentID) async throws -> [MediaSeason] {
    guard contentID.provider == .anime365, let seriesID = contentID.integerValue else {
      throw MediaError.invalidContent(contentID)
    }
    do {
      let episodes = try await client.performRequest(
        with: EpisodesListRequest(seriesId: seriesID, isActive: true),
        decodingType: ListEnvelope<Episode>.self).data
      let mapped = episodes.compactMap { Anime365Mapper.episode(from: $0) }
      guard !mapped.isEmpty else { return [] }
      return [MediaSeason(id: 1, number: 1, title: "Episodes", episodes: mapped)]
    } catch is CancellationError {
      throw MediaError.transport(.cancelled)
    } catch let error as APIError {
      throw MediaError.transport(Anime365CatalogAdapter.transportError(error))
    } catch {
      throw MediaError.transport(.unknown)
    }
  }
}
