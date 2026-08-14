import Foundation
import KinoPubBackend
import KinoPubDomain

/// kino.pub adapter for the provider-neutral history capability.
public struct HistoryRepositoryAdapter: HistoryRepository {
  private let client: any HTTPClient

  public init(client: any HTTPClient) {
    self.client = client
  }

  public func history(page: Int?) async throws -> HistoryPage {
    do {
      let response = try await client.performRequest(
        with: HistoryRequest(page: page),
        decodingType: HistoryData.self,
        forceRefresh: false
      )
      return HistoryPage(
        entries: response.history.compactMap(Self.map),
        total: response.pagination.total,
        current: response.pagination.current,
        perPage: response.pagination.perpage)
    } catch is CancellationError {
      throw MediaError.transport(.cancelled)
    } catch {
      throw MediaError.transport(.unknown)
    }
  }

  public func clear(_ entry: HistoryEntry) async throws {
    guard entry.contentID.provider == .kinoPub,
          let numericID = entry.contentID.integerValue
    else { throw MediaError.invalidContent(entry.contentID) }
    do {
      if let mediaID = entry.mediaID {
        try await client.performRequest(
          with: ClearHistoryRequest(scope: .media, id: mediaID),
          decodingType: EmptyResponseData.self,
          forceRefresh: false)
      } else {
        try await client.performRequest(
          with: ClearHistoryRequest(scope: .item, id: numericID),
          decodingType: EmptyResponseData.self,
          forceRefresh: false)
      }
    } catch is CancellationError {
      throw MediaError.transport(.cancelled)
    } catch {
      throw MediaError.transport(.unknown)
    }
  }

  private static func map(_ dto: HistoryItem) -> HistoryEntry? {
    guard let contentID = ContentID(provider: .kinoPub, integerValue: dto.item.id) else {
      return nil
    }
    let lastSeen = dto.lastSeen ?? dto.firstSeen ?? dto.time
    return HistoryEntry(
      contentID: contentID,
      kind: MediaKind(rawType: dto.item.type),
      localizedTitle: dto.item.localizedTitle,
      originalTitle: dto.item.originalTitle,
      posterURL: URL(string: dto.item.posters.medium),
      lastSeen: lastSeen.map { Date(timeIntervalSince1970: $0) },
      episodeSubtitle: dto.episodeSubtitle,
      mediaID: dto.media?.id)
  }
}
