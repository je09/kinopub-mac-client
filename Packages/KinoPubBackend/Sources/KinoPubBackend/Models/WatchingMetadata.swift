//
//  WatchingMetadata.swift
//
//

import Foundation

public struct WatchingMetadata: Codable, Hashable, Sendable {
  public let id: Int
  public let video: Int?
  public let season: Int?
  
  public init(id: Int, video: Int? = nil, season: Int? = nil) {
    self.id = id
    self.video = video
    self.season = season
  }
}
