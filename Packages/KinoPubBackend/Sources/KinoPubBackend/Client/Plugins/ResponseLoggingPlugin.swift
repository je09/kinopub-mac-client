//
//  ResponseLoggingPlugin.swift
//
//
//  Created by Kirill Kunst on 21.07.2023.
//

import Foundation
import OSLog
import KinoPubLogging

public final class ResponseLoggingPlugin: APIClientPlugin {

  public init() {}

  public func prepare(_ request: URLRequest) -> URLRequest {
    return request
  }

  public func willSend(_ request: URLRequest) {}

  public func didReceive(_ response: URLResponse, data: Data?) {
    Logger.backend.debug("Response: \(response)")
    guard let data else { return }
    // Bodies are logged for request debugging; cap the slice so oversized payloads don't trip
    // the OSLog formatter (length metadata mismatches surface as "bad range" decode warnings).
    let preview = String(data: data.prefix(2048), encoding: .utf8) ?? ""
    if !preview.isEmpty {
      Logger.backend.debug("Data: \(preview)")
    }
  }
}
