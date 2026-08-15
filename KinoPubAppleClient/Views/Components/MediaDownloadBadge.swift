//
//  MediaDownloadBadge.swift
//  KinoPubAppleClient
//
//  Small badge on an episode card showing whether it's downloaded or downloading. Render-only;
//  status comes from the shared `LibraryViewState`.
//

import SwiftUI
import KinoPubUI

/// Small badge on an episode card showing whether it's downloaded or downloading.
struct MediaDownloadBadge: View {
  @ObservedObject var libraryState: LibraryViewState
  let itemId: Int
  let video: Int?
  let season: Int?

  var body: some View {
    switch libraryState.downloadStatus(itemId: itemId, video: video, season: season) {
    case .downloaded:
      Image(systemName: "arrow.down.circle.fill")
        .font(.system(size: 18))
        .foregroundStyle(.white, Color.accentColor)
        .padding(8)
    case .downloading:
      ProgressView()
        .controlSize(.small)
        .padding(8)
    case .none:
      EmptyView()
    }
  }
}
