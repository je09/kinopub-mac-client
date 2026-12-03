//
//  VideoContentService.swift
//  PTV
//

import Foundation
import KinoPubBackend

nonisolated protocol VideoContentService: Sendable {
  func fetchGenres(type: MediaType?) async throws -> [MediaGenre]
  func fetchCountries() async throws -> [Country]
  func fetchDetails(for id: String) async throws -> SingleItemData<MediaItem>
  func fetchMediaLinks(mediaID: Int) async throws -> MediaLinksData
  func fetchMediaVideoLink(file: String, type: String) async throws -> MediaVideoLinkData
  func fetchWatchingSerials(subscribed: Int?, type: String?) async throws -> ArrayData<WatchingSerial>
  func fetchTVChannels() async throws -> [TVChannel]
}

nonisolated struct VideoContentServiceMock: VideoContentService {
  let showsPlaceholders: Bool

  init(showsPlaceholders: Bool = false) {
    self.showsPlaceholders = showsPlaceholders
  }
  func fetchGenres(type: MediaType?) async throws -> [MediaGenre] {
    return []
  }
  
  func fetchCountries() async throws -> [Country] {
    return []
  }
  
  func fetchDetails(for id: String) async throws -> SingleItemData<MediaItem> {
    return SingleItemData.mock(data: MediaItem.mock(
      posterURL: showsPlaceholders ? "https://preview.local/preview_backdrop_01" : ""))
  }
  
  func fetchMediaLinks(mediaID: Int) async throws -> MediaLinksData {
    MediaLinksData(id: mediaID, files: [], subtitles: nil, thumbnail: nil)
  }
  
  func fetchMediaVideoLink(file: String, type: String) async throws -> MediaVideoLinkData {
    MediaVideoLinkData(url: "")
  }
  
  func fetchWatchingSerials(subscribed: Int?, type: String?) async throws -> ArrayData<WatchingSerial> {
    return ArrayData.mock(data: [])
  }

  func fetchTVChannels() async throws -> [TVChannel] {
    return []
  }
  
}
