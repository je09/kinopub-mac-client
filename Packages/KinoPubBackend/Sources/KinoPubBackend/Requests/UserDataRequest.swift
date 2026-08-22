//
//  UserDataRequest.swift
//
//

import Foundation

public struct UserDataRequest: Endpoint {
  
  public init() {}
  
  public var path: String {
    "/v1/user"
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
