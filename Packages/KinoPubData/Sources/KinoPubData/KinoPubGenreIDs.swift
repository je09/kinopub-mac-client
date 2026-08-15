import Foundation

/// kino.pub website category genre ids used by the sidebar preset sections (verified live from the
/// web app's `/v1/items` calls). Transport constants — Presentation never hardcodes them.
public enum KinoPubGenreID {
  /// Cartoons / cartoon series (Мультфильмы / Мультсериалы).
  public static let cartoons: Int = 23
  /// Anime (Аниме).
  public static let anime: Int = 25
  /// Stand-up (Стендап).
  public static let standup: Int = 101
}
