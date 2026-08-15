import Foundation

/// One entry of the site's "Порядок просмотра:" (watch order) block — the franchise hierarchy
/// (season 1 → part 2 → season 2 → ...) shown on every series page.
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
    guard let blockStart = html.range(of: #"Порядок просмотра:"#) else { return [] }
    let tail = html[blockStart.lowerBound...]
    guard let blockEnd = tail.range(of: #"</ul>"#) else { return [] }
    let block = tail[..<blockEnd.lowerBound]

    var entries: [Anime365WatchOrderEntry] = []
    var searchStart = block.startIndex
    let itemPattern = #"<li[^>]*>(.*?)</li>"#
    while let item = block.range(of: itemPattern, options: .regularExpression, range: searchStart..<block.endIndex) {
      let body = block[item]
      if let link = body.range(of: #"/catalog/[^"-]+-(\d+)"#, options: .regularExpression),
         let id = Int(body[link].filter(\.isNumber)),
         let titleMatch = body.range(of: #">([^<]{3,120})</a>"#, options: .regularExpression) {
        let title = body[titleMatch]
          .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
          .trimmingCharacters(in: .whitespacesAndNewlines)
        let meta = body
          .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        let count = Self.episodeCount(in: String(meta))
        entries.append(Anime365WatchOrderEntry(seriesID: id, title: title, episodeCount: count))
      }
      searchStart = item.upperBound
    }
    return entries
  }

  private static func episodeCount(in meta: String) -> Int? {
    // "... 11 серий, ..." / "... 13 серий ..."
    let pattern = #"(\d+)\s*сери[йя]"#
    guard let match = meta.range(of: pattern, options: .regularExpression) else { return nil }
    return Int(meta[match].filter(\.isNumber))
  }
}
