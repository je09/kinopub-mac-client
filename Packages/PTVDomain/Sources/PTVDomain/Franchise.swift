import Foundation

/// One franchise season (the watch order of a multi-season title), provider-neutral.
///
/// Providers map their own chain (e.g. anime365 series + Shikimori relations) onto this shape:
/// only the season number, its episode count, and the identity of its base title are exposed.
/// Standalone titles have no franchise (an empty list).
public struct FranchiseSeason: Equatable, Hashable, Sendable, Codable {
  /// 1-based season number within the franchise.
  public let number: Int
  /// Total episode count of the season (all its entries merged); drives position offsets for
  /// continuous episode metadata. nil when unknown.
  public let episodeCount: Int?
  /// The season's base title (the first entry of the season's chain) — the route target and the
  /// default-selection anchor for the season that is currently open.
  public let contentID: ContentID

  public init(number: Int, episodeCount: Int?, contentID: ContentID) {
    self.number = number
    self.episodeCount = episodeCount
    self.contentID = contentID
  }
}

/// Resolves the franchise structure of a title and the merged details of its seasons.
///
/// The presentation layer depends on this abstraction only: it never sees provider-specific
/// chain entries, series ids, or merge quirks. `franchise(for:)` returns [] for titles without
/// a franchise or providers that do not support one; `seasonDetails` merges the season's
/// entries into one continuous episode list (numbering quirks are a provider/data concern).
public protocol FranchiseProviding: Sendable {
  /// The franchise seasons of a title, in watch order. [] for standalone titles.
  func franchise(for contentID: ContentID) async -> [FranchiseSeason]

  /// The merged details of one franchise season: its entries' episodes combined into a single
  /// continuous season, the base entry's identity/artwork. nil when unresolvable.
  /// The `contentID` is the title the franchise was requested for (not the season's).
  func seasonDetails(contentID: ContentID, season: FranchiseSeason) async -> MediaDetails?
}
