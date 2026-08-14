import Foundation

/// Stable identifier for a content provider. Values are persisted, so published identifiers must
/// never be renamed even if a transport package or product branding changes.
public struct ProviderID: RawRepresentable, Hashable, Codable, Sendable, CustomStringConvertible {
  public let rawValue: String

  public init?(rawValue: String) {
    let normalized = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !normalized.isEmpty else { return nil }
    self.rawValue = normalized
  }

  public static let kinoPub = ProviderID(validated: "kino.pub")
  public static let anime365 = ProviderID(validated: "anime365")

  public var description: String { rawValue }

  private init(validated rawValue: String) {
    self.rawValue = rawValue
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    let rawValue = try container.decode(String.self)
    guard let value = Self(rawValue: rawValue) else {
      throw DecodingError.dataCorruptedError(
        in: container,
        debugDescription: "Provider identifier must not be empty."
      )
    }
    self = value
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}

/// Opaque, provider-qualified identity. `Kind` prevents IDs from unrelated namespaces from being
/// passed interchangeably. The raw value is deliberately a String because providers may use
/// integers today and UUIDs or slugs later.
public struct ProviderQualifiedID<Kind>: Hashable, Codable, Sendable, CustomStringConvertible {
  public let provider: ProviderID
  public let rawValue: String

  public init?(provider: ProviderID, rawValue: String) {
    let normalized = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalized.isEmpty else { return nil }
    self.provider = provider
    self.rawValue = normalized
  }

  public init?(provider: ProviderID, integerValue: Int) {
    guard integerValue > 0 else { return nil }
    self.provider = provider
    rawValue = String(integerValue)
  }

  public var integerValue: Int? { Int(rawValue) }
  public var description: String { "\(provider.rawValue):\(rawValue)" }

  private enum CodingKeys: String, CodingKey {
    case provider
    case rawValue
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let provider = try container.decode(ProviderID.self, forKey: .provider)
    let rawValue = try container.decode(String.self, forKey: .rawValue)
    guard let value = Self(provider: provider, rawValue: rawValue) else {
      throw DecodingError.dataCorruptedError(
        forKey: .rawValue,
        in: container,
        debugDescription: "Provider-qualified identifier must not be empty."
      )
    }
    self = value
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(provider, forKey: .provider)
    try container.encode(rawValue, forKey: .rawValue)
  }
}

public enum ContentIdentityKind: Sendable {}
public enum EpisodeIdentityKind: Sendable {}
public enum TranslationIdentityKind: Sendable {}
public enum BookmarkFolderIdentityKind: Sendable {}

public typealias ContentID = ProviderQualifiedID<ContentIdentityKind>
public typealias EpisodeID = ProviderQualifiedID<EpisodeIdentityKind>
public typealias TranslationID = ProviderQualifiedID<TranslationIdentityKind>
public typealias BookmarkFolderID = ProviderQualifiedID<BookmarkFolderIdentityKind>

public extension ProviderQualifiedID {
  /// Non-failable construction for values known to be non-empty (legacy numeric fallbacks at the
  /// navigation boundary). Prefer the failable initializers for wire data.
  init(uncheckedProvider provider: ProviderID, rawValue: String) {
    self.provider = provider
    self.rawValue = rawValue
  }
}

extension ProviderQualifiedID: Comparable {
  public static func < (lhs: Self, rhs: Self) -> Bool {
    if lhs.provider.rawValue != rhs.provider.rawValue {
      return lhs.provider.rawValue < rhs.provider.rawValue
    }
    return lhs.rawValue < rhs.rawValue
  }
}
