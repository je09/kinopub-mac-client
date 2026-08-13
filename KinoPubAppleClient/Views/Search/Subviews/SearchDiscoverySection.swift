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
        ForEach(model.browseGenres, id: \.id) { genre in
          GenreBrowseCard(
            genre: genre,
            imageURL: model.genrePosters[genre.id],
            tint: AppleTVCategoryArtwork.tint(forGenreID: genre.id))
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

}

struct GenreBrowseCard: View {
  let genre: Genre
  let imageURL: String?
  let tint: Color

  var body: some View {
    NavigationLink(value: Route.genreCatalog(genre.id, genre.title)) {
      AppleTVCategoryCard(
        title: genre.title,
        imageURL: imageURL,
        imageName: AppleTVCategoryArtwork.imageName(forGenreID: genre.id),
        tint: tint)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(genre.title)
    .accessibilityHint("Browse Movies and TV Shows".localized)
  }
}
