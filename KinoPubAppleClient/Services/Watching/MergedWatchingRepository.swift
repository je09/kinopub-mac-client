//
//  MergedWatchingRepository.swift
//  KinoPubAppleClient
//
//  Watching feeds, local-first: the kino.pub server feed is merged with the Anime365 animelist
//  (watching + planned statuses). Each provider contributes its own entries; the UI shows both.
//

import Foundation
import KinoPubDomain

nonisolated struct MergedWatchingRepository: WatchingRepository {
  private let kino: any WatchingRepository
  private let anime365: (any WatchingRepository)?
  /// Signed-out secondary providers contribute nothing; checked per call because the user connects
  /// and disconnects Anime365 from Settings while the app runs.
  private let isAnime365Authorized: @Sendable () async -> Bool

  init(
    kino: any WatchingRepository,
    anime365: (any WatchingRepository)?,
    isAnime365Authorized: @escaping @Sendable () async -> Bool = { true }
  ) {
    self.kino = kino
    self.anime365 = anime365
    self.isAnime365Authorized = isAnime365Authorized
  }

  func serials() async throws -> [WatchingEntry] {
    let kinoEntries = (try? await kino.serials()) ?? []
    guard await isAnime365Authorized() else { return kinoEntries }
    let animeEntries = (try? await anime365?.serials()) ?? []
    return kinoEntries + animeEntries
  }

  func movies() async throws -> [WatchingEntry] {
    (try? await kino.movies()) ?? []
  }
}
