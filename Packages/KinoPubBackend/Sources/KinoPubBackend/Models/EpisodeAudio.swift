//
//  EpisodeAudio.swift
//
//

import Foundation

public struct EpisodeAudio: Codable, Hashable {
  public let id: Int
  public let index: Int
  public let codec: String
  public let channels: Int
  public let lang: String
  public let type: TypeClass?
  public let author: Author?
}
