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
  /// Non-failable identity construction for callers holding a guaranteed-valid raw value.
  public init(uncheckedProvider provider: ProviderID, rawValue: String) {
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

// MARK: - Cross-provider title identity

/// Logical identity of a title across providers, used as the dedup key when aggregating results.
/// Strongest signal first: any shared external id (MAL / AniList / IMDb), else normalized title+year.
public struct TitleIdentity: Equatable, Hashable, Sendable {
  public let mal: Int?
  public let anilist: Int?
  public let imdb: String?
  public let normalizedTitle: String
  public let year: Int?

  public init(mal: Int?, anilist: Int?, imdb: String?, normalizedTitle: String, year: Int?) {
    self.mal = mal
    self.anilist = anilist
    self.imdb = imdb
    self.normalizedTitle = normalizedTitle
    self.year = year
  }

  /// Titles are the same when any external id intersects, or when the normalized title and year
  /// both match (year nil on both sides is accepted — a title-only match).
  public static func == (lhs: TitleIdentity, rhs: TitleIdentity) -> Bool {
    if lhs.mal != nil, lhs.mal == rhs.mal { return true }
    if lhs.anilist != nil, lhs.anilist == rhs.anilist { return true }
    if lhs.imdb != nil, lhs.imdb == rhs.imdb { return true }
    return lhs.normalizedTitle == rhs.normalizedTitle && lhs.year == rhs.year
  }

  public static func normalize(title: String) -> String {
    title
      .lowercased()
      .split(whereSeparator: \.isWhitespace)
      .joined(separator: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

public extension MediaSummary {
  var titleIdentity: TitleIdentity {
    TitleIdentity(
      mal: nil, anilist: nil, imdb: nil,
      normalizedTitle: TitleIdentity.normalize(title: title),
      year: year > 0 ? year : nil)
  }

  /// Franchise grouping key (season markers stripped); used to collapse seasons in merged results.
  var franchiseKey: String { FranchiseKey.make(from: title) }
}

public extension MediaDetails {
  var titleIdentity: TitleIdentity {
    TitleIdentity(
      mal: metadata.externalIDs.mal,
      anilist: metadata.externalIDs.anilist,
      imdb: metadata.externalIDs.imdb,
      normalizedTitle: TitleIdentity.normalize(title: localizedTitle),
      year: metadata.year)
  }
}

/// Ordered provider preference for duplicate titles (highest priority first). The default order is
/// provided by the composition root; a future user setting may override it.
public struct ProviderRanking: Equatable, Sendable {
  public let order: [ProviderID]

  public init(order: [ProviderID]) {
    self.order = order
  }

  /// Rank of a provider (0 = highest). `nil` when the provider is unranked (kept after ranked ones).
  public func rank(_ provider: ProviderID) -> Int? {
    order.firstIndex(of: provider)
  }

  /// The highest-priority provider among the candidates, or `nil` when none are ranked.
  public func preferredProvider(in candidates: [ProviderID]) -> ProviderID? {
    candidates
      .compactMap { provider -> (ProviderID, Int)? in
        rank(provider).map { (provider, $0) }
      }
      .min { $0.1 < $1.1 }
      .map { $0.0 }
  }
}

/// Collapses provider results by `TitleIdentity`, keeping the highest-ranked provider's entry.
/// Unranked providers keep their entries after ranked ones (never silently dropped). Franchise
/// seasons ("... 3 сезон", "Mushoku Tensei III") collapse into one result per provider so the
/// search does not list every season separately; when a `FranchiseProviding` is available, the
/// season-1 base entry (resolved from the provider's watch order, not title heuristics) becomes
/// the franchise card — that is the entry the details page anchors the franchise view on.
public enum TitleMerger {
  public static func merge(
    _ items: [MediaSummary],
    ranking: ProviderRanking,
    franchise: (any FranchiseProviding)? = nil
  ) async -> [MediaSummary] {
    var winnerByKey: [TitleIdentity: MediaSummary] = [:]
    var order: [TitleIdentity] = []
    for item in items {
      let key = item.titleIdentity
      if let existing = winnerByKey[key] {
        if Self.isHigherPriority(item, than: existing, ranking: ranking) {
          winnerByKey[key] = item
        }
      } else {
        winnerByKey[key] = item
        order.append(key)
      }
    }
    // Group by the provider-scoped franchise key: a kino.pub entry with a similar base title must
    // not replace an Anime365 release.
    var groups: [String: [MediaSummary]] = [:]
    var groupOrder: [String] = []
    for item in order.compactMap({ winnerByKey[$0] }) {
      let key = item.id.provider.rawValue + "|" + item.franchiseKey
      if groups[key] == nil { groupOrder.append(key) }
      groups[key, default: []].append(item)
    }
    var merged: [MediaSummary] = []
    for key in groupOrder {
      let candidates = groups[key] ?? []
      if candidates.count > 1, let franchise, let anchor = candidates.first {
        // The provider's watch order knows the true base of season 1 (the first entry of the
        // season's chain — "Part 2"/specials of the same season have their own ids).
        let seasons = await franchise.franchise(for: anchor.id)
        let base = seasons.first(where: { $0.number == 1 })?.contentID
          ?? seasons.first?.contentID
        if let base, let winner = candidates.first(where: { $0.id == base }) {
          merged.append(winner)
          continue
        }
      }
      merged.append(
        candidates.reduce(candidates[0]) {
          Self.isHigherPriority($1, than: $0, ranking: ranking) ? $1 : $0
        })
    }
    return merged
  }

  private static func isHigherPriority(
    _ candidate: MediaSummary,
    than current: MediaSummary,
    ranking: ProviderRanking
  ) -> Bool {
    switch (ranking.rank(candidate.id.provider), ranking.rank(current.id.provider)) {
    case let (candidateRank?, currentRank?):
      return candidateRank < currentRank
    case (_?, nil):
      return true
    case (nil, _?):
      return false
    case (nil, nil):
      return false // keep the first seen
    }
  }
}
