//
//  SearchDiscoverySection.swift
//  KinoPubAppleClient
//
//  Apple TV-style Browse grid + recently opened titles for an empty search query.
//

import SwiftUI
import KinoPubDomain
import KinoPubUI

struct SearchDiscoverySection: View {
  @ObservedObject var model: SearchModel
  let availableWidth: CGFloat

  var body: some View {
    VStack(alignment: .leading, spacing: 28) {
      browseSection(columnCount: AppleTVLayout.browseColumnCount(availableWidth: availableWidth))
      if !model.recentItems.isEmpty { recentSection }
    }
    .padding(.horizontal, AppleTVLayout.contentInset)
    .padding(.top, 12)
    .padding(.bottom, 24)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityIdentifier(AccessibilityID.searchDiscovery)
  }

  private func browseSection(columnCount: Int) -> some View {
    let columns = Array(
      repeating: GridItem(.fixed(AppleTVLayout.posterWidth), spacing: AppleTVLayout.shelfSpacing),
      count: columnCount)
    return VStack(alignment: .leading, spacing: 0) {
      Text("Browse".localized)
        .font(.system(size: 20, weight: .bold))
        .foregroundStyle(Color.KinoPub.text)
        .frame(height: AppleTVLayout.shelfHeaderHeight)

      LazyVGrid(columns: columns, alignment: .leading, spacing: AppleTVLayout.shelfSpacing) {
        if model.genres.isEmpty {
          ForEach(0..<10, id: \.self) { index in
            AppleTVCategoryCard(
              title: "Browse".localized,
              systemImage: "theatermasks.fill",
              tint: genreTint(index))
              .redacted(reason: .placeholder)
              .opacity(0.45)
          }
        } else {
          ForEach(model.genres, id: \.id) { genre in
            NavigationLink(
              value: Route.filteredCatalogQuery(
                CatalogQuery(kind: .movie, genreID: genre.id),
                genre.title)
            ) {
              AppleTVCategoryCard(
                title: genre.title,
                imageURL: model.genrePosters[genre.id],
                imageName: AppleTVCategoryArtwork.imageName(for: genre.title),
                systemImage: "theatermasks.fill",
                tint: genreTint(genre.id))
            }
            .buttonStyle(.plain)
          }
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Browse".localized)
  }

  private var recentSection: some View {
    MediaShelf(title: "Recent".localized, showsChevron: false, horizontalPadding: 0) {
      ForEach(model.recentItems) { recent in
        NavigationLink(value: Route.detailsByID(recent.id)) {
          recentCard(recent)
        }
        .buttonStyle(.plain)
      }
    }
  }

  private func recentCard(_ recent: RecentSearchItem) -> some View {
    HStack(spacing: 12) {
      CachedAsyncImage(url: URL(string: recent.poster)) { image in
        image.resizable().aspectRatio(contentMode: .fill)
      } placeholder: {
        Color.KinoPub.skeleton
      }
      .frame(width: 100, height: 62)
      .clipped()
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

      VStack(alignment: .leading, spacing: 2) {
        Text(recent.title)
          .font(.system(size: 15, weight: .medium))
          .foregroundStyle(Color.KinoPub.text)
          .lineLimit(2)
        Text(recent.subtitle)
          .font(.system(size: 13))
          .foregroundStyle(Color.KinoPub.subtitle)
          .lineLimit(1)
      }
      .frame(width: 150, alignment: .leading)
    }
    .padding(8)
    .background(Color.KinoPub.surface)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
  }

  private func genreTint(_ id: Int) -> Color {
    [.blue, .purple, .pink, .orange, .teal, .indigo][abs(id) % 6]
  }
}
