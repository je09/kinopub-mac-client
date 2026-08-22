//
//  Country.swift
//
//

import Foundation

public struct Country: Codable, Hashable, Identifiable {
  public let id: Int
  public let title: String

  private enum CodingKeys: String, CodingKey {
    case id = "id"
    case title = "title"
  }
}
