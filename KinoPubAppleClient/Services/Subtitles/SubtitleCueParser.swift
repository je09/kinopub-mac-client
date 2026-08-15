//
//  SubtitleCueParser.swift
//  KinoPubAppleClient
//
//  Parses a WebVTT document into timed cues. The player renders external subtitles (Anime365)
//  from these cues in its own overlay — deterministic, independent of AVFoundation's finicky
//  composition text-track selection.
//

import Foundation

nonisolated struct SubtitleCue: Equatable, Sendable {
  let start: TimeInterval
  let end: TimeInterval
  let text: String
}

nonisolated enum SubtitleCueParser {
  /// Parses a WebVTT document (`WEBVTT` header + `HH:MM:SS.mmm --> HH:MM:SS.mmm` blocks).
  /// Returns [] for any non-VTT content (the provider may return an HTML login page).
  static func parse(_ data: Data) -> [SubtitleCue] {
    guard let text = String(data: data, encoding: .utf8),
          text.hasPrefix("WEBVTT")
    else { return [] }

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
          cues.append(SubtitleCue(start: timing.0, end: timing.1, text: cueText))
        }
        index = cursor
      } else {
        index += 1
      }
    }
    return cues
  }

  /// WebVTT inline styling (<b>, <i>, <u>, <c>, <v>, ruby) renders as literal markup in a plain
  /// Text overlay; strip all tag sequences from the cue text.
  private static func stripTags(_ text: String) -> String {
    text.replacingOccurrences(
      of: "<[^>]+>",
      with: "",
      options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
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
