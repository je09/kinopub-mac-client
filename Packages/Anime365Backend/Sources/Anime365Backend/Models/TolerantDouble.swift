import Foundation

/// Decodes a JSON number or a numeric string into a `Double` (the live API sends scores and
/// episode numbers as strings).
public struct TolerantDouble: Decodable, Sendable {
  public let value: Double?

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if let number = try? container.decode(Double.self) {
      value = number
    } else if let string = try? container.decode(String.self) {
      value = Double(string)
    } else {
      value = nil
    }
  }
}
