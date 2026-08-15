import Foundation

/// One entry of the site's "Порядок просмотра:" (watch order) block — the franchise hierarchy
/// (season 1 → part 2 → season 2 → ...) shown on every series page. The block is a NESTED
/// `<ul><li><ul>...` tree; the parser flattens it in document order (which is the watch order).
public struct Anime365WatchOrderEntry: Equatable, Sendable {
  public let seriesID: Int
  public let title: String
  public let episodeCount: Int?

  public init(seriesID: Int, title: String, episodeCount: Int?) {
    self.seriesID = seriesID
    self.title = title
    self.episodeCount = episodeCount
  }
}

/// Parses the franchise watch-order list from a series page (`m-connections-list`).
public enum Anime365WatchOrderParser {
  public static func parse(from html: String) -> [Anime365WatchOrderEntry] {
    guard let marker = html.range(of: #"Порядок просмотра:"#) else { return [] }
    let tail = html[marker.lowerBound...]
    // The connections card ends at the next `.card` block.
    guard let cardEnd = tail.range(of: #"<div class="card ""#, options: .regularExpression) else {
      return []
    }
    let section = tail[..<cardEnd.lowerBound]

    var entries: [Anime365WatchOrderEntry] = []
    let itemPattern = #"href="/catalog/[^"]+-(\d+)"[^>]*>([^<]{2,120})</a>"#
    var searchStart = section.startIndex
    while let item = section.range(of: itemPattern, options: .regularExpression, range: searchStart..<section.endIndex) {
      let match = section[item]
      guard let id = Int(match.filter(\.isNumber)) else {
        searchStart = item.upperBound
        continue
      }
      let title = match
        .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      // Episode count lives after the link, before the next item's link.
      let afterLink = section[item.upperBound...]
      let meta = afterLink.prefix(400)
      let count = Self.episodeCount(in: String(meta))
      if !title.isEmpty {
        entries.append(Anime365WatchOrderEntry(seriesID: id, title: title, episodeCount: count))
      }
      searchStart = item.upperBound
    }
    return entries
  }

  private static func episodeCount(in meta: String) -> Int? {
    let pattern = #"(\d+)\s*сери[йя]"#
    guard let match = meta.range(of: pattern, options: .regularExpression) else { return nil }
    return Int(meta[match].filter(\.isNumber))
  }
}
