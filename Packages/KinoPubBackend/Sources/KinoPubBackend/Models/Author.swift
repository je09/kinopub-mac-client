//
//  Author.swift
//
//

import Foundation

public struct Author: Codable, Hashable {
  public let id: Int
  public let title: String?
  public let shortTitle: String?
}
