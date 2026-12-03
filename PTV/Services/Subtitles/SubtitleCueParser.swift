//
//  SubtitleCueParser.swift
//  PTV
//
//  Parses a WebVTT or SubRip document into timed cues. The player renders external subtitles
//  (Anime365 .vtt, kino.pub .srt) from these cues in its own overlay — deterministic, independent
//  of AVFoundation's finicky composition text-track selection.
//

import Foundation

nonisolated struct SubtitleCue: Equatable, Sendable {
  let start: TimeInterval
  let end: TimeInterval
  let text: String
}

nonisolated enum SubtitleCueLookup {
  static func text(in cues: [SubtitleCue], at time: TimeInterval) -> String? {
    var lower = 0
    var upper = cues.count
    while lower < upper {
      let middle = (lower + upper) / 2
      if cues[middle].start <= time {
        lower = middle + 1
      } else {
        upper = middle
      }
    }

    guard lower > 0 else { return nil }
    let cue = cues[lower - 1]
    return time < cue.end ? cue.text : nil
  }
}

nonisolated enum SubtitleCueParser {
  /// Parses a WebVTT (`WEBVTT` header) or SubRip document — both are cue blocks introduced by a
  /// `HH:MM:SS,mmm --> HH:MM:SS,mmm` line, so one scanner covers them. `shift` is the provider's
  /// declared timing offset, applied to every cue.
  ///
  /// Returns [] for anything that yields no timing line (a provider may answer a stale signed link
  /// with an HTML error page).
  static func parse(_ data: Data, shift: TimeInterval = 0) -> [SubtitleCue] {
    guard let text = Self.decode(data), !Self.isMarkup(text) else { return [] }

    var cues: [SubtitleCue] = []
    let lines = text.components(separatedBy: .newlines)
    var index = 0
    while index < lines.count {
      let line = lines[index]
      if let timing = Self.timing(in: line) {
        // Collect the cue text lines that follow.
        var cueLines: [String] = []
        var cursor = index + 1
        while cursor < lines.count {
          let candidate = lines[cursor].trimmingCharacters(in: .whitespaces)
          if candidate.isEmpty { break }
          if Self.timing(in: lines[cursor]) != nil { break }
          cueLines.append(candidate)
          cursor += 1
        }
        let cueText = Self.stripTags(cueLines.joined(separator: "\n"))
        if !cueText.isEmpty {
          cues.append(SubtitleCue(
            start: max(timing.0 + shift, 0),
            end: max(timing.1 + shift, 0),
            text: cueText))
        }
        index = cursor
      } else {
        index += 1
      }
    }
    return cues
  }

  /// WebVTT inline styling (<b>, <i>, <u>, <c>, <v>, ruby) and SubRip's `{\an8}` positioning
  /// render as literal markup in a plain Text overlay; strip both.
  private static func stripTags(_ text: String) -> String {
    text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
      .replacingOccurrences(of: "\\{[^}]*\\}", with: "", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// kino.pub's Russian .srt files are commonly windows-1251, which decodes as nil in UTF-8.
  private static func decode(_ data: Data) -> String? {
    if let text = String(data: data, encoding: .utf8) { return text }
    let cp1251 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsCyrillic.rawValue))
    return String(data: data, encoding: String.Encoding(rawValue: cp1251))
  }

  /// An expired signed link answers with an HTML page; it has no timing lines, but bailing out
  /// early keeps a whole error document from being scanned line by line.
  private static func isMarkup(_ text: String) -> Bool {
    let head = text.prefix(200).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return head.hasPrefix("<!doctype") || head.hasPrefix("<html") || head.hasPrefix("{")
  }

  private static func timing(in line: String) -> (TimeInterval, TimeInterval)? {
    // WEBVTT timestamps: [HH:]MM:SS.mmm --> [HH:]MM:SS.mmm
    let parts = line.components(separatedBy: "-->")
    guard parts.count == 2,
          let start = Self.timestamp(parts[0]),
          let end = Self.timestamp(parts[1])
    else { return nil }
    return (start, end)
  }

  private static func timestamp(_ raw: String) -> TimeInterval? {
    let cleaned = raw.trimmingCharacters(in: .whitespaces)
    // Split on the last two colons to tolerate the optional hours component.
    let pieces = cleaned.split(separator: ":")
    guard (2...3).contains(pieces.count) else { return nil }
    let secondsPart = String(pieces.last ?? "")
    let seconds = Double(secondsPart.replacingOccurrences(of: ",", with: "."))
    let minutes = Double(pieces.dropLast().last ?? "")
    let hours = pieces.count == 3 ? Double(pieces.first ?? "") : nil
    guard let seconds, let minutes else { return nil }
    return (hours ?? 0) * 3600 + minutes * 60 + seconds
  }
}
