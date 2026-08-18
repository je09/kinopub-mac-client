import SwiftUI

public protocol ContentItemPresentable: Identifiable {
  var contentPosterURL: URL? { get }
  var contentTitle: String { get }
  var contentSubtitle: String { get }
  var contentIMDbRating: Double? { get }
  var contentKinopoiskRating: Double? { get }
  /// MyAnimeList score (anime providers); nil hides the badge.
  var contentMalRating: Double? { get }
  var isContentPlaceholder: Bool { get }
}

public struct ContentItemView<Item: ContentItemPresentable>: View {
  private let item: Item

  public init(item: Item) {
    self.item = item
  }

  public var body: some View {
    VStack(alignment: .center) {
      ZStack {
        image
        if !item.isContentPlaceholder { ratingsBlock }
      }
      VStack(alignment: .center) {
        Text(item.isContentPlaceholder ? "Placeholder" : item.contentTitle)
          .lineLimit(2)
          .font(.headline)
          .foregroundStyle(Color.KinoPub.text)
        Text(item.isContentPlaceholder ? "Placeholder" : item.contentSubtitle)
          .lineLimit(2)
          .font(.subheadline)
          .foregroundStyle(Color.KinoPub.subtitle)
      }
      .padding(.horizontal, 8)
    }
    .background(Color.clear)
    .redacted(reason: item.isContentPlaceholder ? .placeholder : [])
    .opacity(item.isContentPlaceholder ? 0.45 : 1)
    .shimmering(active: item.isContentPlaceholder)
  }

  private var image: some View {
    Color.KinoPub.skeleton
      .aspectRatio(2.0 / 3.0, contentMode: .fit)
      .frame(maxWidth: .infinity)
      .overlay {
        CachedAsyncImage(url: item.contentPosterURL) { image in
          image
            .resizable()
            .renderingMode(.original)
            .aspectRatio(contentMode: .fill)
        } placeholder: {
          Color.KinoPub.skeleton
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
  }

  private var ratingsBlock: some View {
    VStack {
      Spacer()
      ContentItemRatingView(
        imdbScore: item.contentIMDbRating,
        kinopoiskScore: item.contentKinopoiskRating,
        malScore: item.contentMalRating)
        .padding(.bottom, 8)
    }
  }
}
