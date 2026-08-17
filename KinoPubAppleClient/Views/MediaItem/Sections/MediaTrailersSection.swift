//
//  MediaTrailersSection.swift
//  KinoPubAppleClient
//
//  Trailer shelf; holds its place with a skeleton until the item loads. Renders display data from
//  the model's Domain projection; the player route is model-provided.
//

import SwiftUI
import KinoPubUI

struct MediaTrailersSection: View {
  @ObservedObject var model: MediaItemModel
  @Environment(\.openPlayer) private var openPlayer

  @ViewBuilder
  var body: some View {
    if model.heroDisplay.trailerURL != nil, let intent = model.trailerIntent() {
      MediaShelf(title: "Trailers".localized, showsChevron: false) {
        Button {
          openPlayer(intent)
        } label: {
          EpisodeCard(
            imageURL: model.trailerThumbnailURL,
            title: "Trailer",
            width: 290)
        }
        .buttonStyle(.plain)
      }
    } else if let route = model.firstEpisodeRoute() {
      // Providers without a trailer (Anime365) still get a "watch now" entry point: play the
      // first episode from the trailer shelf position.
      MediaShelf(title: "Watch".localized, showsChevron: false) {
        NavigationLink(value: route) {
          EpisodeCard(
            imageURL: model.heroDisplay.posterURL,
            title: "Episode 1",
            width: 290)
        }
        .buttonStyle(.plain)
      }
    } else if !model.itemLoaded {
      // Whether a trailer exists is known only once the item loads; hold its place until then.
      MediaShelf(title: "Trailers".localized, showsChevron: false) {
        EpisodeCard(imageURL: nil, title: "Trailer", width: 290)
          .redacted(reason: .placeholder)
      }
    }
  }
}
