//
//  SportChannel.swift
//  KinoPubAppleClient
//
//  Render-only TV channel for the Sport screen. Doubles as the EPG guide's channel reference, so
//  the guide service and the Sport views both consume provider-type-free values. The mapping from
//  the transport channel lives here (Services), keeping the Views Backend-import metric honest.
//

import Foundation
import KinoPubBackend

struct SportChannel: Identifiable, Hashable {
  let id: Int
  let title: String
  /// Secondary name used by the XMLTV title matching (may be nil).
  let name: String?
  let logo: String
  let stream: String

  static func from(_ channel: TVChannel) -> SportChannel {
    SportChannel(
      id: channel.id,
      title: channel.title,
      name: channel.name,
      logo: channel.logo ?? "",
      stream: channel.stream)
  }
}
