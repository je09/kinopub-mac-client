import Foundation

/// The uniform `{ "data": ... }` response wrapper used by most endpoints.
public struct Envelope<Payload: Decodable>: Decodable, Sendable where Payload: Sendable {
  public let data: Payload

  public init(data: Payload) {
    self.data = data
  }
}

/// A list payload: `{ "data": [ ... ] }`.
public typealias ListEnvelope<Item: Decodable & Sendable> = Envelope<[Item]>
