//
//  ArrayData.swift
//
//
//  Created by Kirill Kunst on 6.08.2023.
//

import Foundation

public struct ArrayData<T: Codable>: Codable {
  
  public var items: [T]

  public init(items: [T]) {
    self.items = items
  }

  public init(from decoder: Decoder) throws {
    if let values = try? decoder.singleValueContainer().decode([T].self) {
      items = values
      return
    }
    let container = try decoder.container(keyedBy: CodingKeys.self)
    items = try container.decode([T].self, forKey: .items)
  }

  private enum CodingKeys: String, CodingKey { case items }
  
  public static func mock(data: [T]) -> ArrayData {
    return ArrayData(items: data)
  }
  
}
