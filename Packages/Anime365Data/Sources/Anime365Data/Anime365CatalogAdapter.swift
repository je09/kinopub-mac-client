import Foundation
import Anime365Backend
import KinoPubDomain

/// Anime365 catalog browsing: `/series` list + search.
///
/// Pagination note: the API uses an `afterId` cursor, while the domain contract is offset-based.
/// The adapter serves pages by locally slicing the provider's list (`afterId` support is added once
/// the cursor can ride the domain query).
public struct Anime365CatalogAdapter: CatalogRepository {
  private let client: any HTTPClient
  /// The user's watched episode count per series (the animelist); nil when unavailable.
  private let watchedCounts: (@Sendable () async -> [Int: Int])?
  /// Page size for local offset slicing.
  public var pageSize: Int

  public init(
    client: any HTTPClient,
    pageSize: Int = 50,
    watchedCounts: (@Sendable () async -> [Int: Int])? = nil
  ) {
    self.client = client
    self.pageSize = pageSize
    self.watchedCounts = watchedCounts
  }

  public func mediaSummaries(
    query: MediaQuery,
    forceRefresh: Bool
  ) async throws -> CatalogPage<MediaSummary> {
    let request = SeriesListRequest(
      query: query.query,
      order: query.sort,
      year: query.year.flatMap(Int.init))
    let envelope = try await client.performRequest(
      with: request,
      decodingType: ListEnvelope<Series>.self)
    let all = envelope.data.compactMap(Anime365Mapper.summary)
    let pageItems = Array(all.dropFirst(query.offset).prefix(pageSize))
    let hasMore = query.offset + pageItems.count < all.count
    return CatalogPage(
      items: pageItems,
      offset: query.offset,
      total: all.count,
      hasMore: hasMore)
  }

  public func mediaDetails(contentID: ContentID) async throws -> MediaDetails {
    guard contentID.provider == .anime365, let id = contentID.integerValue else {
      throw MediaError.invalidContent(contentID)
    }
    do {
      let series = try await client.performRequest(
        with: SeriesDetailRequest(id: id),
        decodingType: Envelope<Series>.self).data
      let episodes = try await client.performRequest(
        with: EpisodesListRequest(seriesId: id, isActive: true),
        decodingType: ListEnvelope<Episode>.self).data
      // Runtimes live on the translations list (one entry per episode); prefer the first active
      // translation of each episode.
      let translations = try await client.performRequest(
        with: TranslationsListRequest(seriesId: id),
        decodingType: ListEnvelope<Translation>.self).data
      let durations = Anime365Mapper.durationsByEpisode(from: translations)
      let watchedCount = await watchedCounts?()[id]
      guard let details = Anime365Mapper.details(
        from: series, episodes: episodes, durationsByEpisode: durations, watchedCount: watchedCount) else {
        throw MediaError.invalidContent(contentID)
      }
      return details
    } catch let error as MediaError {
      throw error
    } catch is CancellationError {
      throw MediaError.transport(.cancelled)
    } catch let error as APIError {
      throw MediaError.transport(Self.transportError(error))
    } catch {
      throw MediaError.transport(.unknown)
    }
  }

  static func transportError(_ error: APIError) -> ProviderError {
    switch error {
    case .unauthorized: return .unauthorized
    case .forbidden: return .unauthorized
    case .notFound: return .httpStatus(404)
    case .rateLimited: return .rateLimited(retryAfter: nil)
    case .cancelled: return .cancelled
    case .server: return .httpStatus(500)
    case .backend(_, _): return .httpStatus(403)
    case .network, .decoding, .invalidURL, .unexpected: return .unknown
    }
  }
}
