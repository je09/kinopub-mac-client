//
//  MediaListGridView.swift
//  KinoPubAppleClient
//
//  A "see all" grid of already-loaded media items (a search section / Home shelf / Related opened
//  in full). Uses the full transport item because those producers still hold `MediaItem` values;
//  the search feature uses `SearchMediaGridView` with domain summaries instead.
//

import SwiftUI
import KinoPubBackend
import KinoPubUI

extension MediaItem: @retroactive ContentItemPresentable {
  public var contentPosterURL: URL? { URL(string: posters.medium) }
  public var contentTitle: String { localizedTitle }
  public var contentSubtitle: String { originalTitle }
  public var contentIMDbRating: Double? { imdbRating }
  public var contentKinopoiskRating: Double? { kinopoiskRating }
  public var isContentPlaceholder: Bool { skeleton ?? false }
}

struct MediaListGridView: View {
  let items: [MediaItem]
  let title: String
  
  var body: some View {
    WidthReader { width in
      ScrollView {
        LazyVGrid(columns: PosterGridLayout.columns(width: width), spacing: 16) {
          ForEach(items, id: \.id) { item in
            NavigationLink(value: MediaRoute.content(for: item)) {
              PosterCard(imageURL: item.posters.medium, title: item.localizedTitle, width: nil)
            }
            .buttonStyle(.plain)
          }
        }
        .padding(16)
      }
    }
    .kinoScreen(title)
  }
}
