//
//  MediaDisplayFallbacks.swift
//  KinoPubAppleClient
//
//  DTO→Domain fallback helpers used by DTO-free section inputs. Lives outside Views so
//  presentation stays free of provider literals.
//

import Foundation
import KinoPubBackend
import KinoPubData
import KinoPubDomain

nonisolated enum MediaDisplayFallbacks {
  /// Maps a legacy DTO to `MediaDetails`; the mock/loaded kino.pub item always maps, so this only
  /// degrades to the skeleton for structurally invalid input.
  static func details(from dto: MediaItem) -> MediaDetails {
    KinoPubMediaMapper.mapDetails(dto) ?? skeletonDetails
  }

  /// Empty display details used before the first fetch (skeleton state).
  static var skeletonDetails: MediaDetails {
    let contentID = ContentID(provider: .kinoPub, rawValue: "0")
      ?? ContentID(uncheckedProvider: .kinoPub, rawValue: "0")
    return MediaDetails(
      contentID: contentID,
      kind: MediaKind(rawType: "movie"),
      localizedTitle: "",
      originalTitle: "",
      artwork: MediaArtwork(small: nil, medium: nil, large: nil, wide: nil),
      metadata: MediaMetadata(),
      isInWatchlist: false)
  }
}

nonisolated extension Bookmark {
  /// Legacy DTO → provider-neutral folder mapping (bookmark list still renders the DTO).
  var libraryFolder: LibraryFolder? {
    guard let id = BookmarkFolderID(provider: .kinoPub, integerValue: id) else { return nil }
    return LibraryFolder(id: id, title: title, itemCount: Int(count))
  }
}
