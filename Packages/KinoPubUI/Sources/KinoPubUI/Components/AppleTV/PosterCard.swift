//
//  PosterCard.swift
//
//
//  Apple TV-style vertical poster card with optional Top-10 rank, ratings and caption.
//

import SwiftUI
import KinoPubDomain

public struct PosterCard: View {

  private let imageURL: String?
  private let title: String?
  private let subtitle: String?
  private let rank: Int?
  private let imdbRating: Double?
  private let kinopoiskRating: Double?
  private let malRating: Double?
  /// Fixed tile width for horizontal carousels. `nil` makes the card FILL its container (a responsive
  /// grid column) at a 2:3 aspect ratio instead of a fixed size.
  private let width: CGFloat?
  private let cornerRadius: CGFloat

  public init(imageURL: String?,
              title: String? = nil,
              subtitle: String? = nil,
              rank: Int? = nil,
              imdbRating: Double? = nil,
              kinopoiskRating: Double? = nil,
              malRating: Double? = nil,
              width: CGFloat? = AppleTVLayout.posterWidth,
              cornerRadius: CGFloat = 10) {
    self.imageURL = imageURL
    self.title = title
    self.subtitle = subtitle
    self.rank = rank
    self.imdbRating = imdbRating
    self.kinopoiskRating = kinopoiskRating
    self.malRating = malRating
    self.width = width
    self.cornerRadius = cornerRadius
  }

  private var hasRatings: Bool {
    (imdbRating ?? 0) > 0 || (kinopoiskRating ?? 0) > 0 || (malRating ?? 0) > 0
  }

  public var body: some View {
    let stack = VStack(alignment: .leading, spacing: 6) {
      poster
      if title != nil || subtitle != nil {
        caption
      }
    }
    if let width {
      stack.frame(width: width)
    } else {
      stack.frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var image: some View {
    CachedAsyncImage(url: URL(string: imageURL ?? "")) { image in
      image
        .resizable()
        .renderingMode(.original)
        .aspectRatio(contentMode: .fill)
    } placeholder: {
      Color.KinoPub.skeleton
    }
  }

  private var poster: some View {
    // Fixed width → exact frame; flexible → a 2:3 box that fills the column (responsive grids).
    posterBox
      .clipped()
      .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
      .overlay(alignment: .bottom) {
        if hasRatings {
          ContentItemRatingView(
            imdbScore: imdbRating,
            kinopoiskScore: kinopoiskRating,
            malScore: malRating)
            .fixedSize()
            .scaleEffect(0.7, anchor: .bottom)
            .padding(.bottom, 6)
        }
      }
      .overlay(alignment: .topLeading) {
        if let rank {
          Text("\(rank)")
            .font(.system(size: 40, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 4, x: 0, y: 1)
            .padding(.leading, 8)
            .padding(.top, 4)
        }
      }
  }

  @ViewBuilder
  private var posterBox: some View {
    if let width {
      image.frame(width: width, height: width * 1.5)
    } else {
      Color.KinoPub.skeleton
        .aspectRatio(2.0 / 3.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .overlay { image }
    }
  }

  private var caption: some View {
    VStack(alignment: .leading, spacing: 1) {
      if let title {
        Text(title)
          .font(.headline)
          .foregroundStyle(Color.KinoPub.text)
          .lineLimit(1)
      }
      if let subtitle {
        Text(subtitle)
          .font(.subheadline)
          .foregroundStyle(Color.KinoPub.subtitle)
          .lineLimit(1)
      }
    }
  }

  /// Unified loading placeholder used across all poster grids. Pass `width: nil` for a responsive
  /// (column-filling) placeholder that matches a flexible grid's real cells.
  public static func placeholder(width: CGFloat? = 140) -> some View {
    PosterCard(imageURL: nil, title: "Placeholder", width: width)
      .redacted(reason: .placeholder)
      .opacity(0.45)
  }
}

extension PosterCard {
  /// Summary-backed tile: the poster, the title, and the provider ratings (IMDb / Kinopoisk /
  /// MAL) in one place, so callers never repeat the rating wiring.
  public init(
    media: MediaSummary,
    title: String? = nil,
    rank: Int? = nil,
    width: CGFloat? = AppleTVLayout.posterWidth,
    cornerRadius: CGFloat = 10
  ) {
    self.init(
      imageURL: media.posters.medium,
      title: title ?? media.localizedTitle,
      subtitle: title == nil ? media.originalTitle : nil,
      rank: rank,
      imdbRating: media.imdbRating,
      kinopoiskRating: media.kinopoiskRating,
      malRating: media.malRating,
      width: width,
      cornerRadius: cornerRadius)
  }
}
