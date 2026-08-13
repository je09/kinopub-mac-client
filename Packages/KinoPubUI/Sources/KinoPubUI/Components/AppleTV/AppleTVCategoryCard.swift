import SwiftUI

/// Apple TV-style browse tile used for genres, collections and library destinations.
public struct AppleTVCategoryCard: View {
  private let title: String
  private let imageURL: String?
  private let imageName: String?
  private let systemImage: String?
  private let tint: Color
  private let showsTitle: Bool

  public init(
    title: String,
    imageURL: String? = nil,
    imageName: String? = nil,
    systemImage: String? = nil,
    tint: Color = .accentColor,
    showsTitle: Bool = true
  ) {
    self.title = title
    self.imageURL = imageURL
    self.imageName = imageName
    self.systemImage = systemImage
    self.tint = tint
    self.showsTitle = showsTitle
  }

  public var body: some View {
    ZStack(alignment: .bottomLeading) {
      artwork
        .saturation(0.68)
        .contrast(1.12)
        .brightness(-0.06)

      // Apple TV genre artwork uses a strong, genre-specific colour grade rather than presenting
      // the source image unchanged. `.color` preserves luminance and replaces hue; the following
      // gradient restores highlight depth and guarantees contrast for the bottom caption.
      tint.opacity(0.52)
        .blendMode(.color)

      LinearGradient(
        colors: [
          tint.opacity(0.24),
          .clear,
          Color.black.opacity(0.18),
          Color.black.opacity(0.9)
        ],
        startPoint: .topLeading,
        endPoint: .bottom)

      if let systemImage {
        Image(systemName: systemImage)
          .font(.system(size: 34, weight: .semibold))
          .foregroundStyle(.white.opacity(0.9))
          .padding(14)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }

      if showsTitle {
        Text(title)
          .font(.system(size: 17, weight: .bold))
          .foregroundStyle(.white)
          .lineLimit(3)
          .padding(14)
      }
    }
    .frame(width: AppleTVLayout.posterWidth, height: AppleTVLayout.posterWidth * 1.5)
    .compositingGroup()
    .clipped()
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .accessibilityLabel(title)
  }

  @ViewBuilder
  private var artwork: some View {
    if let imageName {
      Image(imageName)
        .resizable()
        .renderingMode(.original)
        .aspectRatio(contentMode: .fill)
    } else {
      CachedAsyncImage(url: URL(string: imageURL ?? "")) { image in
        image
          .resizable()
          .renderingMode(.original)
          .aspectRatio(contentMode: .fill)
      } placeholder: {
        LinearGradient(
          colors: [tint.opacity(0.9), tint.opacity(0.35), Color.black.opacity(0.8)],
          startPoint: .topLeading,
          endPoint: .bottomTrailing)
      }
    }
  }
}

public enum AppleTVCategoryArtwork {
  public static let browseGenreIDs = [2, 1, 9, 7, 6, 4, 5]

  public static func imageName(forGenreID id: Int) -> String? {
    [
      1: "category_comedy",
      2: "category_action",
      4: "category_scifi",
      5: "category_fantasy",
      6: "category_family",
      7: "category_thriller",
      9: "category_drama"
    ][id]
  }

  public static func tint(forGenreID id: Int) -> Color {
    [
      1: Color(red: 0.18, green: 0.72, blue: 0.48),
      2: Color(red: 1.0, green: 0.38, blue: 0.08),
      4: Color(red: 0.18, green: 0.72, blue: 0.82),
      5: Color(red: 0.56, green: 0.30, blue: 0.86),
      6: Color(red: 0.92, green: 0.28, blue: 0.56),
      7: Color(red: 0.18, green: 0.42, blue: 0.76),
      9: Color(red: 0.12, green: 0.34, blue: 0.58)
    ][id] ?? .accentColor
  }
}
