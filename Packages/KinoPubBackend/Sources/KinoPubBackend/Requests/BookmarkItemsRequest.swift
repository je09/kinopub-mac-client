//
//  File.swift
//  
//

import Foundation

public struct BookmarkItemsRequest: Endpoint {

  private var id: String

  public init(id: String) {
    self.id = id
  }

  public var path: String {
    "/v1/bookmarks/\(id)"
  }

  public var method: HTTPMethod {
    .get
  }

  public var parameters: HTTPParameters? {
    nil
  }

  public var headers: [String: String]? {
    nil
  }

  public var forceSendAsGetParams: Bool { false }
}
