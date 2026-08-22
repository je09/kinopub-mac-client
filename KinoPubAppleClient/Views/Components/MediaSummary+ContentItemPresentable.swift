import Foundation
import KinoPubDomain
import KinoPubUI

/// Lets the shared content grid render provider-neutral `MediaSummary` values.
extension MediaSummary: ContentItemPresentable {
  public var contentPosterURL: URL? {
    URL(string: posters.medium.isEmpty ? posters.small : posters.medium)
  }

  public var contentTitle: String { localizedTitle }

  public var contentSubtitle: String { originalTitle }

  public var contentIMDbRating: Double? { imdbRating }

  public var contentKinopoiskRating: Double? { kinopoiskRating }

  public var contentMalRating: Double? { malRating }

  public var isContentPlaceholder: Bool { isSkeleton }
}
