import Foundation
import KinoPubDomain

/// Single source of truth for the Anime365 type taxonomy: which series types are seasons, which
/// episode entries are real episodes, and how a series type maps to the domain kind. The mapper
/// and the franchise chain both delegate here, so the OVA/ONA/special rules live in one place.
public enum Anime365Types {
  // MARK: Series types

  public static let tv = "tv"
  public static let ova = "ova"
  public static let ona = "ona"
  public static let movie = "movie"
  public static let special = "special"
  public static let tvSpecial = "tv_special"
  public static let music = "music"

  // MARK: Episode extras (not real episodes)

  /// OP/ED and trailer entries whose numbers collide with the real ones.
  public static let opening = "opening"
  public static let ending = "ending"
  public static let other = "other"
  public static let preview = "preview"

  private static let extraEpisodeTypes: Set<String> = [opening, ending, other, preview]

  /// Whether an episode entry is a real episode. OVA/ONA/movie/special series carry matching
  /// episode types ("ova", "movie", …); only the OP/ED/trailer extras are not episodes. Missing
  /// types count as episodes (legacy rows).
  public static func isEpisodeType(_ type: String?) -> Bool {
    guard let type else { return true }
    return !extraEpisodeTypes.contains(type)
  }

  /// Whether a series entry is a season. Specials (`special`/`tv_special`) are extra content and
  /// are dropped from franchises; TV/OVA/ONA/movie/music entries are legit seasons (e.g.
  /// Bubblegum Crisis is an OVA franchise).
  public static func isSeasonSeries(_ type: String?) -> Bool {
    type != special && type != tvSpecial
  }

  /// The domain kind for a series type: movies map to `.movie`, everything else to `.anime` (the
  /// provider's catalog is anime; unknown types stay visible rather than hiding episodes).
  public static func mediaKind(from type: String?) -> MediaKind {
    switch type {
    case movie: return .movie
    default: return .anime
    }
  }
}
