import Foundation
import Anime365Backend
import KinoPubDomain

/// One franchise season (the Shikimori-derived watch order): the season number + ALL of its
/// anime365 series ids (the base entry and any "Part 2"/special continuations whose episodes
/// belong to the same season).
public struct Anime365WatchOrderEntry: Equatable, Sendable {
  public let seasonNumber: Int
  public let seriesIDs: [Int]
  public let episodeCount: Int?

  public init(seasonNumber: Int, seriesIDs: [Int], episodeCount: Int?) {
    self.seasonNumber = seasonNumber
    self.seriesIDs = seriesIDs
    self.episodeCount = episodeCount
  }
}

/// Anime365 watching feeds built from the site animelist (statuses + watched episode counts) and
/// the catalog's airing flag. Local-first mirror of the kino.pub watching capability.
public actor Anime365WatchingRepository: WatchingRepository {
  private let client: any HTTPClient
  private let siteClient: any HTTPClient
  private let animelist: Anime365AnimelistRepository
  /// Cached animelist rows + airing list; the watching tabs call this repeatedly.
  private var cachedRows: [Int: Anime365AnimelistRepository.AnimelistRow]?
  private var cachedAiring: [Series]?
  private var cacheDate: Date?
  /// The franchise watch order per series id + the chain series by MAL id (the search collapse
  /// and the franchise view resolve the same chains repeatedly).
  private var watchOrderCache: [Int: [Anime365WatchOrderEntry]] = [:]
  private var seriesByMAL: [Int: Series] = [:]

  private static let cacheTTL: TimeInterval = 300

  public init(client: any HTTPClient, siteClient: any HTTPClient, animelist: Anime365AnimelistRepository) {
    self.client = client
    self.siteClient = siteClient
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

  /// The user's watched episode count per series (the site animelist "N / total" rows).
  public func watchedCounts() async throws -> [Int: Int] {
    try await rows().compactMapValues(\.watchedEpisodes)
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
      guard let entry = try? await Self.entry(seriesID: seriesID, row: row, client: client),
            // Only series with genuinely unwatched episodes belong in "new episodes".
            entry.newCount != nil
      else { continue }
      entries.append(entry)
    }
    return entries
  }

  /// The user's animelist series (watching + planned) that are airing — the "new episodes" feed
  /// analog. Only the user's own titles appear, like the kino.pub subscribed feed.
  public func newEpisodes() async throws -> [WatchingEntry] {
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

  public func movies() async throws -> [WatchingEntry] { [] }

  /// The franchise seasons via public APIs only (no HTML): the anime365 `myAnimeListId` maps to
  /// Shikimori (same ids), whose `/related` exposes the prequel/sequel chain; each MAL id maps
  /// back to an anime365 series. The result is ordered from the first season to the latest.
  public func watchOrder(seriesID: Int) async throws -> [Anime365WatchOrderEntry] {
    if let cached = watchOrderCache[seriesID] { return cached }
    guard let malID = try await self.myAnimeListID(seriesID: seriesID) else { return [] }
    let chain = try await Self.franchiseChain(malID: malID)
    // Collapse parts/specials into their season: the roman numeral (or "N сезон"/"Season N") in
    // the romaji/ru title gives the season; entries without a marker are season 1. Keep the
    // fullest series of each distinct season (the special before the real season has 1 episode),
    // ordered by the season number so the franchise shows Сезон 1..N.
    // Group every chain entry into its season. Only specials (`tv_special`/`special`) are
    // dropped — OVA/ONA/movie entries are legit seasons (e.g. Bubblegum Crisis is an OVA
    // franchise). The remaining chain order puts the base entry before its "Part 2" continuation,
    // so the season's series are already ordered for a continuous episode merge.
    var bySeason: [Int: (ids: [Int], totalEpisodes: Int)] = [:]
    for id in chain {
      guard let series = try? await self.series(malID: id) else { continue }
      if series.type == "tv_special" || series.type == "special" { continue }
      let season = Self.seasonNumber(of: series)
      var bucket = bySeason[season] ?? (ids: [], totalEpisodes: 0)
      bucket.ids.append(series.id)
      bucket.totalEpisodes += series.numberOfEpisodes ?? 0
      bySeason[season] = bucket
    }
    let entries = bySeason.keys.sorted().compactMap { season -> Anime365WatchOrderEntry? in
      guard let bucket = bySeason[season], !bucket.ids.isEmpty else { return nil }
      return Anime365WatchOrderEntry(
        seasonNumber: season,
        seriesIDs: bucket.ids,
        episodeCount: bucket.totalEpisodes > 0 ? bucket.totalEpisodes : nil)
    }
    watchOrderCache[seriesID] = entries
    return entries
  }

  /// Season number from the romaji roman numeral / RU "N сезон" / "Season N"; no marker = 1.
  static func seasonNumber(of series: Series) -> Int {
    let romaji = series.titles?["romaji"] ?? series.titles?["en"] ?? ""
    if let match = romaji.range(of: #"\b(IV|IX|V?I{1,3}|X)\b"#, options: .regularExpression) {
      let map: [String: Int] = ["I": 1, "II": 2, "III": 3, "IV": 4, "V": 5,
                                "VI": 6, "VII": 7, "VIII": 8, "IX": 9, "X": 10]
      if let number = map[romaji[match].uppercased()] { return number }
    }
    let ru = series.titles?["ru"] ?? ""
    if let match = ru.range(of: #"(\d+)\s*сезон"#, options: .regularExpression),
       let number = Int(ru[match].filter(\.isNumber)), number > 0 {
      return number
    }
    if let match = romaji.range(of: #"(?i)season\s+(\d+)"#, options: .regularExpression),
       let number = Int(romaji[match].filter(\.isNumber)), number > 0 {
      return number
    }
    return 1
  }

  private func myAnimeListID(seriesID: Int) async throws -> Int? {
    let series = try await client.performRequest(
      with: SeriesDetailRequest(id: seriesID),
      decodingType: Envelope<Series>.self).data
    return series.myAnimeListId
  }

  private func series(malID: Int) async throws -> Series? {
    if let cached = seriesByMAL[malID] { return cached }
    let response = try await client.performRequest(
      with: SeriesListRequest(myAnimeListId: malID),
      decodingType: ListEnvelope<Series>.self).data
    guard let first = response.first else { return nil }
    seriesByMAL[malID] = first
    return first
  }

  /// Prequel/sequel chain via Shikimori's public API (the shikimori id equals the MAL id).
  static func franchiseChain(malID: Int) async throws -> [Int] {
    let session = URLSession.shared
    func related(_ id: Int) async throws -> [(relation: String, id: Int)] {
      guard let url = URL(string: "https://shikimori.io/api/animes/\(id)/related") else { return [] }
      var request = URLRequest(url: url)
      request.setValue("application/json", forHTTPHeaderField: "Accept")
      request.setValue("pTV (macOS)", forHTTPHeaderField: "User-Agent")
      // The relations are the only franchise link source: a transient failure (429/5xx) would
      // truncate the chain and silently drop the later seasons. Retry with a short backoff.
      for attempt in 0..<3 {
        do {
          let (data, response) = try await session.data(for: request)
          guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            if attempt < 2 {
              try await Task.sleep(nanoseconds: 400_000_000 * UInt64(attempt + 1))
              continue
            }
            return []
          }
          let payload = try JSONDecoder().decode([RelatedItem].self, from: data)
          return payload.compactMap { item -> (String, Int)? in
            guard let anime = item.anime, let relation = item.relation else { return nil }
            return (relation, anime.id)
          }
        } catch {
          if attempt < 2 {
            try await Task.sleep(nanoseconds: 400_000_000 * UInt64(attempt + 1))
            continue
          }
          throw error
        }
      }
      return []
    }
    // Walk prequels from the current back to the first season.
    var chain: [Int] = []
    var seen = Set<Int>()
    var cursor = malID
    while let cursorID = Optional(cursor), !seen.contains(cursorID), cursorID > 0 {
      seen.insert(cursorID)
      chain.append(cursorID)
      let rels = try await related(cursorID)
      guard let next = rels.first(where: { $0.relation == "Prequel" })?.id else { break }
      cursor = next
    }
    chain.reverse()
    // Continue through the sequels after the current.
    cursor = malID
    var sequels: [Int] = []
    while true {
      let rels = try await related(cursor)
      guard let next = rels.first(where: { $0.relation == "Sequel" })?.id,
            !seen.contains(next)
      else { break }
      seen.insert(next)
      sequels.append(next)
      cursor = next
    }
    return chain + sequels
  }

  private struct RelatedItem: Decodable {
    struct Anime: Decodable { let id: Int }
    let relation: String?
    let anime: Anime?
  }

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
      newCount: Self.newCount(total: series.numberOfEpisodes, watched: row.watchedEpisodes))
  }

  /// Unwatched episodes for the user, when the animelist reports the watched count.
  private static func newCount(total: Int?, watched: Int?) -> Int? {
    guard let total, let watched, total > watched else { return nil }
    return total - watched
  }
}
