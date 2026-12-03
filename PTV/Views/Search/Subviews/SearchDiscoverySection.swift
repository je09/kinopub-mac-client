//
//  SearchDiscoverySection.swift
//  PTV
//
//  Apple TV-style Browse grid + recently opened titles for an empty search query.
//

import SwiftUI
import PTVDomain
import PTVUI

struct SearchDiscoverySection: View {
  @ObservedObject var model: SearchModel
  let availableWidth: CGFloat

  var body: some View {
    VStack(alignment: .leading, spacing: 28) {
      browseSection(columnCount: browseColumnCount)
      if !model.recentItems.isEmpty { recentSection }
    }
    .padding(.horizontal, horizontalInset)
    .padding(.top, 12)
    .padding(.bottom, 24)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityIdentifier(AccessibilityID.searchDiscovery)
  }

  private var horizontalInset: CGFloat {
#if os(iOS)
    availableWidth < 600 ? 16 : AppleTVLayout.contentInset
#else
    AppleTVLayout.contentInset
#endif
  }

  private var gridSpacing: CGFloat {
#if os(iOS)
    availableWidth < 600 ? 12 : AppleTVLayout.shelfSpacing
#else
    AppleTVLayout.shelfSpacing
#endif
  }

  private var browseColumnCount: Int {
#if os(iOS)
    if availableWidth < 600 { return 2 }
#endif
    let contentWidth = max(0, availableWidth - horizontalInset * 2)
    return max(1, Int((contentWidth + gridSpacing) / (AppleTVLayout.posterWidth + gridSpacing)))
  }

  private var browseCardWidth: CGFloat {
#if os(iOS)
    if availableWidth < 600 {
      return max(0, (availableWidth - horizontalInset * 2 - gridSpacing) / 2)
    }
#endif
    return AppleTVLayout.posterWidth
  }

  private func browseSection(columnCount: Int) -> some View {
    let columns = Array(
      repeating: GridItem(.fixed(browseCardWidth), spacing: gridSpacing),
      count: columnCount)
    return VStack(alignment: .leading, spacing: 0) {
      Text("Browse".localized)
        .font(.system(size: 20, weight: .bold))
        .foregroundStyle(Color.PTV.text)
        .frame(height: AppleTVLayout.shelfHeaderHeight)

      LazyVGrid(columns: columns, alignment: .leading, spacing: gridSpacing) {
        ForEach(model.browseGenres, id: \.id) { genre in
          GenreBrowseCard(
            genre: genre,
            imageURL: model.genrePosters[genre.id],
            tint: AppleTVBrowseArtwork.tint(forGenreID: genre.id),
            width: browseCardWidth)
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Browse".localized)
  }

  private var recentSection: some View {
    MediaShelf(title: "Recent".localized, showsChevron: false, horizontalPadding: 0) {
      ForEach(model.recentItems) { recent in
        NavigationLink(value: Route.content(recent.id)) {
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
        Color.PTV.skeleton
      }
      .frame(width: 100, height: 62)
      .clipped()
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

      VStack(alignment: .leading, spacing: 2) {
        Text(recent.title)
          .font(.system(size: 15, weight: .medium))
          .foregroundStyle(Color.PTV.text)
          .lineLimit(2)
        Text(recent.subtitle)
          .font(.system(size: 13))
          .foregroundStyle(Color.PTV.subtitle)
          .lineLimit(1)
      }
      .frame(width: 150, alignment: .leading)
    }
    .padding(8)
    .background(Color.PTV.surface)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
  }

}

struct GenreBrowseCard: View {
  let genre: Genre
  let imageURL: String?
  let tint: Color
  let width: CGFloat

  init(
    genre: Genre,
    imageURL: String?,
    tint: Color,
    width: CGFloat = AppleTVLayout.posterWidth
  ) {
    self.genre = genre
    self.imageURL = imageURL
    self.tint = tint
    self.width = width
  }

  var body: some View {
    NavigationLink(value: Route.genreCatalog(genre.id, genre.title)) {
      AppleTVBrowseCard(
        title: genre.title,
        imageURL: imageURL,
        imageName: AppleTVBrowseArtwork.imageName(forGenreID: genre.id),
        tint: tint,
        width: width)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(genre.title)
    .accessibilityHint("Browse Movies and TV Shows".localized)
  }
}
