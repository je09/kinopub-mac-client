//
//  LocalFirstHistoryRepository.swift
//  KinoPubAppleClient
//
//  History, local-first: the server history (kino.pub) is merged with the locally recorded watch
//  marks (the app's own resume/finished state — kino.pub AND anime365 titles). The server sync is
//  best-effort; local-only entries (e.g. anime365-watched titles, which the kino.pub history never
//  contains) are resolved to summaries through the provider catalogs. Dedup is additive: the local
//  entries never remove server-provided ones.
//

import Foundation
import KinoPubDomain

nonisolated struct LocalFirstHistoryRepository: HistoryRepository {
  private let provider: any HistoryRepository
  private let localEntries: @Sendable () async -> [LocalWatchEntry]
  private let resolveSummary: @Sendable (ContentID) async -> MediaSummary?
  private let clearLocal: @Sendable (ContentID) async -> Void

  init(
    provider: any HistoryRepository,
    localEntries: @escaping @Sendable () async -> [LocalWatchEntry],
    resolveSummary: @escaping @Sendable (ContentID) async -> MediaSummary?,
    clearLocal: @escaping @Sendable (ContentID) async -> Void
  ) {
    self.provider = provider
    self.localEntries = localEntries
    self.resolveSummary = resolveSummary
    self.clearLocal = clearLocal
  }

  func history(page: Int?) async throws -> HistoryPage {
    let server = (try? await provider.history(page: page))
      ?? HistoryPage(entries: [], total: 0, current: 1, perPage: 50)
    // The local watch marks ride on the first page; later pages are the server's.
    guard page == nil || page == 1 else { return server }

    var locals: [HistoryEntry] = []
    for entry in await localEntries() {
      guard let summary = await resolveSummary(entry.id) else { continue }
      locals.append(HistoryEntry(
        contentID: summary.id,
        kind: MediaKind(rawType: summary.type),
        localizedTitle: summary.title,
        originalTitle: summary.title,
        posterURL: URL(string: summary.posters.medium),
        lastSeen: entry.record.updatedAt,
        episodeSubtitle: Self.episodeSubtitle(for: entry),
        mediaID: nil,
        isPlaceholder: false))
    }
    guard !locals.isEmpty else { return server }

    var seen = Set(server.entries.map(\.contentID))
    let merged = server.entries + locals.filter { seen.insert($0.contentID).inserted }
    let sorted = merged.sorted { ($0.lastSeen ?? .distantPast) > ($1.lastSeen ?? .distantPast) }
    return HistoryPage(
      entries: sorted,
      total: server.total + (merged.count - server.entries.count),
      current: server.current,
      perPage: server.perPage)
  }

  func clear(_ entry: HistoryEntry) async throws {
    // Server-side clear where supported (the kino.pub entry carries a media id); the local mark is
    // always removed so clearing an anime365-watched title forgets it locally too.
    if entry.mediaID != nil {
      try? await provider.clear(entry)
    }
    await clearLocal(entry.contentID)
  }

  private static func episodeSubtitle(for entry: LocalWatchEntry) -> String? {
    guard let season = entry.season, let episode = entry.episode else { return nil }
    return "S\(season)E\(episode)"
  }
}
