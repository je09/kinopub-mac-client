import Foundation

/// The site's animelist statuses (MAL-style numeric codes) — the server-side analog of the app's
/// watched state: "просмотрено" ↔ completed, "смотрю" ↔ watching, etc.
/// The site's animelist status codes (verified from the edit form's select): 0 = planned,
/// 1 = watching, 2 = completed, 3 = on hold, 4 = dropped; 99 removes the entry.
public enum Anime365AnimelistStatus: Int, CaseIterable, Hashable, Sendable {
  case planned = 0
  case watching = 1
  case completed = 2
  case onHold = 3
  case dropped = 4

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
