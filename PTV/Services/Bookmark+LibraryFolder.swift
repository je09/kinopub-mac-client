//
//  Bookmark+LibraryFolder.swift
//  PTV
//
//  Legacy kino.pub bookmark DTO → provider-neutral folder mapping (the bookmarks list still renders
//  the transport `Bookmark` value until its screen migrates fully).
//

import KinoPubBackend
import PTVDomain

nonisolated extension Bookmark {
  /// Legacy DTO → provider-neutral folder mapping (bookmark list still renders the DTO).
  var libraryFolder: LibraryFolder? {
    guard let id = BookmarkFolderID(provider: .kinoPub, integerValue: id) else { return nil }
    return LibraryFolder(id: id, title: title, itemCount: Int(count))
  }
}
