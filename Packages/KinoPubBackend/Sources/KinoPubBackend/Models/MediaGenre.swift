//
//  MediaGenre.swift
//  
//
//  Created by Kirill Kunst on 28.07.2023.
//

import Foundation

public struct MediaGenre: Codable, Identifiable, Hashable {
  public let id: Int
  public let title: String
  public let type: MediaType?
  public let rawType: String?

  public init(id: Int, title: String, type: MediaType? = nil) {
    self.id = id
    self.title = title
    self.type = type
    self.rawType = type?.rawValue
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(Int.self, forKey: .id)
    title = try container.decode(String.self, forKey: .title)
    rawType = try container.decodeIfPresent(String.self, forKey: .type)
    type = rawType.flatMap(MediaType.init(rawValue:))
  }

  private enum CodingKeys: String, CodingKey { case id, title, type }
}
