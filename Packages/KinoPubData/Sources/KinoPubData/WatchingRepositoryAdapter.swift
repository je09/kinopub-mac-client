import Foundation
import KinoPubBackend
import KinoPubDomain

public enum WatchingEntryMapper {
  public static func map(_ dto: WatchingSerial) -> WatchingEntry? {
    guard let contentID = ContentID(provider: .kinoPub, integerValue: dto.id) else {
      return nil
    }
    return WatchingEntry(
      contentID: contentID,
      kind: MediaKind(rawType: dto.type),
      localizedTitle: dto.localizedTitle,
      originalTitle: dto.originalTitle,
      posterURL: URL(string: dto.posters.medium),
      totalEpisodes: dto.total,
      watchedEpisodes: dto.watched,
      newCount: dto.new)
  }
}

/// kino.pub adapter for the provider-neutral watching capability.
public struct WatchingRepositoryAdapter: WatchingRepository {
  private let client: any HTTPClient

  public init(client: any HTTPClient) {
    self.client = client
  }

  public func serials() async throws -> [WatchingEntry] {
    let response = try await client.performRequest(
      with: WatchingSerialsRequest(subscribed: 1, type: nil),
      decodingType: ArrayData<WatchingSerial>.self,
      forceRefresh: false
    )
    return response.items.compactMap(WatchingEntryMapper.map)
  }

  public func movies() async throws -> [WatchingEntry] {
    let response = try await client.performRequest(
      with: WatchingMoviesRequest(),
      decodingType: ArrayData<WatchingSerial>.self,
      forceRefresh: false
    )
    return response.items.compactMap(WatchingEntryMapper.map)
  }
}
