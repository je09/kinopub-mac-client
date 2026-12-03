import SwiftUI

/// Shared Apple TV-style artwork tile for genres, collections and library destinations.
public struct AppleTVBrowseCard: View {
  private let title: String
  private let imageURL: String?
  private let imageName: String?
  private let systemImage: String?
  private let tint: Color
  private let showsTitle: Bool
  private let width: CGFloat

  public init(
    title: String,
    imageURL: String? = nil,
    imageName: String? = nil,
    systemImage: String? = nil,
    tint: Color = .accentColor,
    showsTitle: Bool = true,
    width: CGFloat = AppleTVLayout.posterWidth
  ) {
    self.title = title
    self.imageURL = imageURL
    self.imageName = imageName
    self.systemImage = systemImage
    self.tint = tint
    self.showsTitle = showsTitle
    self.width = width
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
    .frame(width: width, height: width * 1.5)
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

public enum AppleTVBrowseArtwork {
  /// Curated cards backed by exact `/v1/genres?type=movie` IDs, in discovery order.
  public static let browseGenreIDs = [
    2, 1, 9, 7, 12, 4, 5, 8, 17, 13, 10,
    6, 23, 25, 3, 15, 18, 24, 19, 20, 101, 14
  ]

  public static func imageName(forGenreID id: Int) -> String? {
    [
      1: "category_comedy",
      2: "category_action",
      3: "category_autobiography",
      4: "category_scifi",
      5: "category_fantasy",
      6: "category_family",
      7: "category_thriller",
      8: "category_adventure",
      9: "category_drama",
      10: "category_melodrama",
      12: "category_horror",
      13: "category_detective",
      14: "category_western",
      15: "category_military",
      17: "category_crime",
      18: "category_historical",
      19: "category_musical",
      20: "category_sport",
      23: "category_animation",
      24: "category_documentray",
      25: "category_anime",
      101: "category_standup"
    ][id]
  }

  public static func tint(forGenreID id: Int) -> Color {
    let palette = [
      Color(red: 1.0, green: 0.38, blue: 0.08),
      Color(red: 0.18, green: 0.72, blue: 0.48),
      Color(red: 0.12, green: 0.34, blue: 0.58),
      Color(red: 0.18, green: 0.42, blue: 0.76),
      Color(red: 0.72, green: 0.18, blue: 0.28),
      Color(red: 0.18, green: 0.72, blue: 0.82),
      Color(red: 0.56, green: 0.30, blue: 0.86),
      Color(red: 0.92, green: 0.28, blue: 0.56)
    ]
    guard let index = browseGenreIDs.firstIndex(of: id) else { return .accentColor }
    return palette[index % palette.count]
  }

  /// Stable collection colours prevent every card from receiving the same purple grade.
  public static func tint(forCollectionID id: Int) -> Color {
    let palette = [
      Color(red: 0.96, green: 0.34, blue: 0.08),
      Color(red: 0.16, green: 0.62, blue: 0.78),
      Color(red: 0.52, green: 0.30, blue: 0.84),
      Color(red: 0.16, green: 0.68, blue: 0.43),
      Color(red: 0.88, green: 0.25, blue: 0.52),
      Color(red: 0.12, green: 0.38, blue: 0.72)
    ]
    return palette[abs(id) % palette.count]
  }
}
