//
//  MediaCardStatusBadge.swift
//  KinoPubAppleClient
//
//  Unified status corner-badges for a media card (poster/landscape) sourced from the single client
//  library state, so watched / downloaded / downloading reads are identical on every screen. Layered
//  as an overlay at call sites because the card components live in KinoPubUI (which can't see the
//  app's LibraryRepository-backed projection) — this keeps the dependency direction clean.
//

import SwiftUI
import KinoPubBackend
import KinoPubDomain
import KinoPubUI

struct MediaCardStatusBadge: View {
  @Environment(\.libraryViewState) private var libraryState
  private let itemID: Int?
  private let isSeries: Bool
  private let serverWatched: Bool
  /// Whether to show the "watched" check (hidden on Continue Watching, where it's redundant).
  var showsWatched: Bool

  init(item: MediaItem, showsWatched: Bool = true) {
    itemID = item.id
    isSeries = item.isSeries
    serverWatched = item.videos?.first?.isWatched ?? false
    self.showsWatched = showsWatched
  }

  init(summary: MediaSummary, showsWatched: Bool = true) {
    itemID = summary.id.provider == .kinoPub ? summary.id.integerValue : nil
    isSeries = summary.isSeries
    serverWatched = false
    self.showsWatched = showsWatched
  }

  var body: some View {
    let downloaded = itemID.map { libraryState?.isDownloadedAny(itemId: $0) ?? false } ?? false
    let downloading = !downloaded
      && (itemID.map { libraryState?.isDownloadingAny(itemId: $0) ?? false } ?? false)
    let watched = showsWatched
      && !isSeries
      && (itemID.map {
        libraryState?.movieWatched(itemId: $0, serverWatched: serverWatched) ?? false
      } ?? false)

    HStack(spacing: 4) {
      if watched { badge("eye.fill") }
      if downloaded {
        badge("arrow.down.circle.fill")
      } else if downloading {
        ProgressView()
          .controlSize(.mini)
          .padding(4)
          .background(Circle().fill(.black.opacity(0.45)))
      }
    }
    .padding(6)
  }

  private func badge(_ systemName: String) -> some View {
    Image(systemName: systemName)
      .font(.system(size: 16, weight: .semibold))
      .foregroundStyle(.white, Color.accentColor)
      .padding(3)
      .background(Circle().fill(.black.opacity(0.35)))
  }
}
