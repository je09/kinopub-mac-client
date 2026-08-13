import Foundation
import SwiftUI

/// Apple TV-style browse tile used for genres, collections and library destinations.
public struct AppleTVCategoryCard: View {
  private let title: String
  private let imageURL: String?
  private let imageName: String?
  private let systemImage: String
  private let tint: Color

  public init(
    title: String,
    imageURL: String? = nil,
    imageName: String? = nil,
    systemImage: String,
    tint: Color = .accentColor
  ) {
    self.title = title
    self.imageURL = imageURL
    self.imageName = imageName
    self.systemImage = systemImage
    self.tint = tint
  }

  public var body: some View {
    ZStack(alignment: .bottomLeading) {
      artwork
        .saturation(0.82)
        .contrast(1.08)
        .brightness(-0.04)

      LinearGradient(
        colors: [.black.opacity(0.16), .clear, .black.opacity(0.22), .black.opacity(0.9)],
        startPoint: .top,
        endPoint: .bottom)

      Image(systemName: systemImage)
        .font(.system(size: 34, weight: .semibold))
        .foregroundStyle(.white.opacity(0.9))
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

      Text(title)
        .font(.system(size: 17, weight: .bold))
        .foregroundStyle(.white)
        .lineLimit(3)
        .padding(14)
    }
    .frame(width: AppleTVLayout.posterWidth, height: AppleTVLayout.posterWidth * 1.5)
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
  public static func imageName(for title: String) -> String? {
    let value = title
      .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
      .lowercased()

    for (keywords, name) in mappings where keywords.contains(where: value.contains) {
      return "category_\(name)"
    }
    return nil
  }

  private static let mappings: [([String], String)] = [
    (["боевик", "action"], "action"),
    (["приключ", "adventure"], "adventure"),
    (["мульт", "animation", "cartoon"], "animation"),
    (["аниме", "anime"], "anime"),
    (["биограф", "autobiograph", "biograph"], "autobiography"),
    (["катастроф", "catastroph", "disaster"], "catastrophy"),
    (["комеди", "comedy"], "comedy"),
    (["концерт", "concert"], "concert"),
    (["кримин", "crime"], "crime"),
    (["детектив", "detective", "mystery"], "detective"),
    (["документ", "document"], "documentray"),
    (["мелодрам", "роман", "melodrama", "romance"], "melodrama"),
    (["истор", "histor"], "historical"),
    (["драм", "drama"], "drama"),
    (["семейн", "family"], "family"),
    (["фэнтези", "fantasy"], "fantasy"),
    (["ужас", "horror"], "horror"),
    (["детск", "kids", "children"], "kids"),
    (["военн", "military", "war"], "military"),
    (["мюзикл", "musical"], "musical"),
    (["фантаст", "sci-fi", "science fiction"], "scifi"),
    (["спорт", "sport"], "sport"),
    (["стендап", "stand-up", "standup"], "standup"),
    (["триллер", "thriller"], "thriller"),
    (["вестерн", "western"], "western")
  ]
}
