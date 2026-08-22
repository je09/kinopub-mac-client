import Foundation
import Anime365Backend
import KinoPubDomain

/// Anime365 favorites (official bookmarks): list via `GET /api/series/favorites`, toggle via
/// `POST /api/series/{id}/favorite`. Discovered on the live API (smotret-anime.com) — the OpenAPI
/// docs omit it. Requires an authorized session (`access_token`).
public struct Anime365FavoritesRepository: BookmarkFolderItemsRepository {
  private let client: any HTTPClient

  public init(client: any HTTPClient) {
    self.client = client
  }

  public func items(in folderID: BookmarkFolderID) async throws -> [MediaSummary] {
    guard folderID.provider == .anime365 else {
      throw MediaError.invalidContent(ContentID(
        uncheckedProvider: folderID.provider,
        rawValue: folderID.rawValue))
    }
    do {
      let envelope = try await client.performRequest(
        with: FavoritesListRequest(),
        decodingType: ListEnvelope<Series>.self)
      return envelope.data.compactMap(Anime365Mapper.summary)
    } catch is CancellationError {
      throw MediaError.transport(.cancelled)
    } catch let error as APIError {
      throw MediaError.transport(Anime365CatalogAdapter.transportError(error))
    } catch {
      throw MediaError.transport(.unknown)
    }
  }
}

// MARK: - Requests

/// `GET /api/series/favorites` — the user's favorite series.
public struct FavoritesListRequest: Endpoint {
  public init() {}
  public var path: String { "/series/favorites" }
}

/// `POST /api/series/{id}/favorite` — toggles a series in the user's favorites.
public struct FavoriteToggleRequest: Endpoint {
  public let id: Int
  public init(id: Int) { self.id = id }
  public var path: String { "/series/\(id)/favorite" }
  public var method: HTTPMethod { .post }
}
