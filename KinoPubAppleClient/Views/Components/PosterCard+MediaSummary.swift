import Foundation
import KinoPubDomain
import KinoPubUI

extension PosterCard {
  /// Summary-backed tile: the poster, the title, and the provider ratings (IMDb / Kinopoisk /
  /// MAL) in one place, so callers never repeat the rating wiring.
  init(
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
