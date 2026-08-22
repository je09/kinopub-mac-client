//
//  MediaItem+ContentItemPresentable.swift
//  KinoPubAppleClient
//
//  Legacy kino.pub DTO conformance kept out of Views/ (so the presentation Backend-import metric
//  only counts views). MainView's catalog grid still renders `MediaItem` values until the catalog
//  migration lands; after that this extension can go away.
//

import Foundation
import KinoPubBackend
import KinoPubUI

extension MediaItem: @retroactive ContentItemPresentable {
  public var contentPosterURL: URL? { URL(string: posters.medium) }
  public var contentTitle: String { localizedTitle }
  public var contentSubtitle: String { originalTitle }
  public var contentIMDbRating: Double? { imdbRating }
  public var contentKinopoiskRating: Double? { kinopoiskRating }

  public var contentMalRating: Double? { nil }
  public var isContentPlaceholder: Bool { skeleton ?? false }
}
