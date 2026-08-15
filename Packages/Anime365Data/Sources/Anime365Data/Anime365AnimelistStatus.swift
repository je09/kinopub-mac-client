import Foundation

/// The site's animelist statuses (MAL-style numeric codes) — the server-side analog of the app's
/// watched state: "просмотрено" ↔ completed, "смотрю" ↔ watching, etc.
public enum Anime365AnimelistStatus: Int, CaseIterable, Hashable, Sendable {
  case watching = 1
  case completed = 2
  case onHold = 3
  case dropped = 4
  case planned = 5

  public var title: String {
    switch self {
    case .watching: return "Смотрю"
    case .completed: return "Просмотрено"
    case .onHold: return "Отложено"
    case .dropped: return "Брошено"
    case .planned: return "Запланировано"
    }
  }
}
