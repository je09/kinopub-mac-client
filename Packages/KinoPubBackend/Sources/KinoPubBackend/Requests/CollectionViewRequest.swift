//
//  CollectionViewRequest.swift
//
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation

public struct CollectionViewRequest: Endpoint {

  private let id: Int
  private let page: Int?

  public init(id: Int, page: Int? = nil) {
    self.id = id
    self.page = page
  }

  public var path: String {
    "/v1/collections/view"
  }

  public var method: HTTPMethod {
    .get
  }

  public var parameters: HTTPParameters? {
    var parameters: HTTPParameters = ["id": id]
    if let page { parameters["page"] = page }
    return parameters
  }

  public var headers: [String: String]? {
    nil
  }

  public var forceSendAsGetParams: Bool { false }
}
