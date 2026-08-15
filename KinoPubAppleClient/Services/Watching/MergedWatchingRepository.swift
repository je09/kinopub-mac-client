//
//  MergedWatchingRepository.swift
//  KinoPubAppleClient
//
//  Watching feeds, local-first: the kino.pub server feed is merged with the Anime365 animelist
//  (watching + planned statuses). Each provider contributes its own entries; the UI shows both.
//

import Foundation
import Anime365Data
import KinoPubDomain

nonisolated struct MergedWatchingRepository: WatchingRepository {
  private let kino: any WatchingRepository
  private let anime365: Anime365WatchingRepository?

  init(kino: any WatchingRepository, anime365: Anime365WatchingRepository?) {
    self.kino = kino
    self.anime365 = anime365
  }

  func serials() async throws -> [WatchingEntry] {
    let kinoEntries = (try? await kino.serials()) ?? []
    let animeEntries = (try? await anime365?.serials()) ?? []
    return kinoEntries + animeEntries
  }

  func movies() async throws -> [WatchingEntry] {
    (try? await kino.movies()) ?? []
  }
}
