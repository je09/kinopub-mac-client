import Foundation
import Anime365Backend
import KinoPubDomain

/// Anime365 watching feeds built from the site animelist (statuses + watched episode counts) and
/// the catalog's airing flag. Local-first mirror of the kino.pub watching capability.
public actor Anime365WatchingRepository: WatchingRepository {
  private let client: any HTTPClient
  private let animelist: Anime365AnimelistRepository
  /// Cached animelist rows + airing list; the watching tabs call this repeatedly.
  private var cachedRows: [Int: Anime365AnimelistRepository.AnimelistRow]?
  private var cachedAiring: [Series]?
  private var cacheDate: Date?

  private static let cacheTTL: TimeInterval = 300

  public init(client: any HTTPClient, animelist: Anime365AnimelistRepository) {
    self.client = client
    self.animelist = animelist
  }

  private func rows() async throws -> [Int: Anime365AnimelistRepository.AnimelistRow] {
    if let cachedRows, let cacheDate, Date().timeIntervalSince(cacheDate) < Self.cacheTTL {
      return cachedRows
    }
    let fresh = try await animelist.fetchRows()
    cachedRows = fresh
    cacheDate = Date()
    return fresh
  }

  private func airing() async throws -> [Series] {
    if let cachedAiring, let cacheDate, Date().timeIntervalSince(cacheDate) < Self.cacheTTL {
      return cachedAiring
    }
    let fresh = try await client.performRequest(
      with: SeriesListRequest(isAiring: true),
      decodingType: ListEnvelope<Series>.self).data
    cachedAiring = fresh
    cacheDate = Date()
    return fresh
  }

  /// The user's animelist (watching + planned) resolved into watching entries.
  public func serials() async throws -> [WatchingEntry] {
    let rows = try await rows()
    let wanted: Set<Anime365AnimelistStatus> = [.watching, .planned]
    var entries: [WatchingEntry] = []
    for (seriesID, row) in rows where wanted.contains(row.status) {
      guard let entry = try? await Self.entry(seriesID: seriesID, row: row, client: client) else {
        continue
      }
      entries.append(entry)
    }
    return entries
  }

  /// Airing series with recent episodes (the "new episodes" feed analog).
  public func newEpisodes() async throws -> [WatchingEntry] {
    let series = try await airing()
    let rows = try? await rows()
    return series.compactMap { item -> WatchingEntry? in
      let row = rows?[item.id]
      return WatchingEntry(
        contentID: ContentID(provider: .anime365, integerValue: item.id)
          ?? ContentID(uncheckedProvider: .anime365, rawValue: String(item.id)),
        kind: Self.watchingKind(from: item.type),
        localizedTitle: Anime365Mapper.title(of: item) ?? "",
        originalTitle: Anime365Mapper.romajiTitle(of: item) ?? "",
        posterURL: URL(string: item.posterUrlSmall ?? ""),
        totalEpisodes: item.numberOfEpisodes,
        watchedEpisodes: row?.watchedEpisodes,
        newCount: row.map { row in
          let watched = row.watchedEpisodes ?? 0
          let total = item.numberOfEpisodes ?? 0
          return total > watched ? total - watched : nil
        } ?? nil)
    }
  }

  public func movies() async throws -> [WatchingEntry] { [] }

  /// The watching screen buckets series by kino.pub content types; anime series belong to the
  /// "Serial" bucket (MediaKind.anime has its own wire value that the filter would drop).
  private static func watchingKind(from type: String?) -> MediaKind {
    let kind = Anime365Mapper.kind(from: type)
    return kind == .movie ? .movie : .serial
  }

  private static func entry(
    seriesID: Int,
    row: Anime365AnimelistRepository.AnimelistRow,
    client: any HTTPClient
  ) async throws -> WatchingEntry {
    let series = try await client.performRequest(
      with: SeriesDetailRequest(id: seriesID),
      decodingType: Envelope<Series>.self).data
    return WatchingEntry(
      contentID: ContentID(provider: .anime365, integerValue: series.id)
        ?? ContentID(uncheckedProvider: .anime365, rawValue: String(series.id)),
      kind: Self.watchingKind(from: series.type),
      localizedTitle: Anime365Mapper.title(of: series) ?? "",
      originalTitle: Anime365Mapper.romajiTitle(of: series) ?? "",
      posterURL: URL(string: series.posterUrlSmall ?? ""),
      totalEpisodes: series.numberOfEpisodes,
      watchedEpisodes: row.watchedEpisodes,
      newCount: nil)
  }
}
