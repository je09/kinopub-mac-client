//
//  WatchingSerialsRequest.swift
//
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation

public struct WatchingSerialsRequest: Endpoint {

  // Live API semantics: nil/0 returns non-subscribed suggestions; 1 returns the user's watchlist.
  // New Episodes must therefore use 1 and filter `new > 0` client-side.
  private var subscribed: Int?
  // The live endpoint currently ignores this parameter. Retained for API compatibility; callers
  // filter the returned subscribed feed by type client-side.
  private var type: String?

  public init(subscribed: Int? = nil, type: String? = nil) {
    self.subscribed = subscribed
    self.type = type
  }

  public var path: String {
    "/v1/watching/serials"
  }

  public var method: HTTPMethod {
    .get
  }

  public var parameters: HTTPParameters? {
    var params: HTTPParameters = [:]
    if let subscribed = subscribed {
      params["subscribed"] = subscribed
    }
    if let type = type {
      params["type"] = type
    }
    return params.isEmpty ? nil : params
  }

  public var headers: [String: String]? {
    nil
  }

  public var forceSendAsGetParams: Bool { false }
}
