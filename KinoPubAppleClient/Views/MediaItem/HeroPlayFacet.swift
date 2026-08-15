//
//  HeroPlayFacet.swift
//  KinoPubAppleClient
//
//  Hero play/resume semantics for the detail page, derived from provider-neutral details. The
//  model supplies the local resume seconds (its progress store) and the local continue fallback.
//

import Foundation
import KinoPubDomain

/// Resume/continue decisions for the hero play button.
struct HeroPlayFacet {
  let details: MediaDetails?
  /// Locally recorded resume seconds for a (season, episode) pair — supplied by the model's store.
  let localResumeSeconds: (Int?, Int?) -> Int
  /// Local continue target (instant resume before the server refetch lands).
  let localContinueTarget: () -> (season: MediaSeason, episode: MediaEpisode)?

  /// Whether the hero play button should read "Continue" rather than "Play"/"Watch".
  var hasResume: Bool {
    if isSeries { return continueTarget != nil }
    let serverTime = Int(details?.videos.first?.watching.position ?? 0)
    let localTime = localResumeSeconds(nil, details?.videos.first?.number)
    return serverTime > 0 || localTime > 0
  }

  /// Resume detail under "Continue": "S{n} · E{n} · {time}" for series, just time for movies.
  var resumeSubtitle: String? {
    guard hasResume else { return nil }
    if isSeries, let target = continueTarget {
      let base = "S\(target.season.number) · E\(target.episode.number)"
      let time = max(
        Int(target.episode.watching.position),
        localResumeSeconds(target.season.number, target.episode.number))
      return time > 0 ? "\(base) · \(Self.resumeTime(time))" : base
    }
    let time = max(
      Int(details?.videos.first?.watching.position ?? 0),
      localResumeSeconds(nil, details?.videos.first?.number))
    return time > 0 ? Self.resumeTime(time) : nil
  }

  /// The episode to start for a series: the continue target if any, else the first playable.
  var seriesPlayEntry: (season: MediaSeason, episode: MediaEpisode)? {
    if let target = continueTarget { return target }
    guard let season = details?.seasons.first,
          let episode = season.episodes.first
    else { return nil }
    return (season, episode)
  }

  /// Every episode in playback order.
  var orderedEpisodes: [(season: MediaSeason, episode: MediaEpisode)] {
    guard let details, details.kind.isSeries else { return [] }
    return details.seasons.flatMap { season in
      season.episodes.map { (season, $0) }
    }
  }

  /// Continue target shared with the Home shelf; falls back to the local store so a just-watched
  /// episode resumes instantly, before the server refetch lands.
  var continueTarget: (season: MediaSeason, episode: MediaEpisode)? {
    guard let details, details.kind.isSeries else { return localContinueTarget() }
    let ordered = orderedEpisodes
    guard let index = ordered.lastIndex(where: { $0.episode.watching.position > 0 || $0.episode.watched })
    else { return localContinueTarget() }
    let entry = ordered[index]
    if entry.episode.watched || entry.episode.watching.isFinished {
      let next = index + 1
      return next < ordered.count ? ordered[next] : nil
    }
    return entry
  }

  var isSeries: Bool { details?.kind.isSeries ?? false }

  static func resumeTime(_ seconds: Int) -> String {
    let duration = Swift.Duration.seconds(seconds)
    return seconds >= 3600
      ? duration.formatted(.time(pattern: .hourMinuteSecond(padHourToLength: 2)))
      : duration.formatted(.time(pattern: .minuteSecond(padMinuteToLength: 2)))
  }
}
