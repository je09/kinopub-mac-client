//
//  VideoContentServiceImpl.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 26.07.2023.
//

import Foundation
import KinoPubBackend

nonisolated final class VideoContentServiceImpl: VideoContentService, Sendable {
  
  private let apiClient: any HTTPClient
  
  init(apiClient: any HTTPClient) {
    self.apiClient = apiClient
  }
  
  func fetchGenres(type: MediaType?) async throws -> [MediaGenre] {
    let request = GenresRequest(type: type)
    let response = try await apiClient.performRequest(
      with: request,
      decodingType: ArrayData<MediaGenre>.self)
    return response.items
  }
  
  func fetchCountries() async throws -> [Country] {
    let request = CountriesRequest()
    let response = try await apiClient.performRequest(
      with: request,
      decodingType: ArrayData<Country>.self)
    return response.items
  }
  
  func fetchDetails(for id: String) async throws -> SingleItemData<MediaItem> {
    let request = ItemDetailsRequest(id: id)
    let response = try await apiClient.performRequest(
      with: request,
      decodingType: SingleItemData<MediaItem>.self)
    return response
  }
  
  func fetchMediaLinks(mediaID: Int) async throws -> MediaLinksData {
    try await apiClient.performRequest(
      with: MediaLinksRequest(mediaID: mediaID),
      decodingType: MediaLinksData.self)
  }
  
  func fetchMediaVideoLink(file: String, type: String) async throws -> MediaVideoLinkData {
    try await apiClient.performRequest(
      with: MediaVideoLinkRequest(file: file, type: type),
      decodingType: MediaVideoLinkData.self)
  }
  
  func fetchWatchingSerials(subscribed: Int?, type: String?) async throws -> ArrayData<WatchingSerial> {
    let request = WatchingSerialsRequest(subscribed: subscribed, type: type)
    let response = try await apiClient.performRequest(
      with: request,
      decodingType: ArrayData<WatchingSerial>.self)
    return response
  }
  
  func fetchTVChannels() async throws -> [TVChannel] {
    let request = TVChannelsRequest()
    let response = try await apiClient.performRequest(
      with: request,
      decodingType: TVChannelsData.self)
    return response.channels
  }
  
}
