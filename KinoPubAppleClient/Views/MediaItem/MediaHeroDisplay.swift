//
//  MediaHeroDisplay.swift
//  KinoPubAppleClient
//
//  DTO-free display value for the hero block's pure presentation reads (title, artwork, plot,
//  badges, ratings). Built from `MediaDetails`; playback/resume actions stay model-driven.
//

import Foundation
import KinoPubDomain

struct MediaHeroDisplay {
  var localizedTitle: String
  let posterURL: String
  let trailerURL: String?
  let plot: String
  let genreLine: String
  let year: Int?
  let country: String?
  /// Formatted runtime for movies (empty for series — durations live in the info block).
  let movieDurationText: String
  let qualityBadge: String?
  let hasAC3: Bool
  let isSeries: Bool
  let isThreeDimensional: Bool
  let inWatchlist: Bool?
  let imdbRating: Double?
  let kinopoiskRating: Double?
  let kinopubRating: Double?
  let malRating: Double?
  /// Server-side resume position of the first movie video (seconds).
  let firstVideoWatchingTime: Int
  /// Episode number of the first movie video (resume lookup).
  let firstVideoNumber: Int?

  init(details: MediaDetails) {
    let artwork = details.artwork
    let metadata = details.metadata
    localizedTitle = details.localizedTitle
    posterURL = artwork.wide?.absoluteString ?? artwork.large?.absoluteString ?? ""
    trailerURL = details.trailerURL?.absoluteString
    plot = metadata.plot ?? ""
    genreLine = MediaHeroDisplay.genreLine(
      kind: details.kind,
      genres: metadata.genres)
    year = metadata.year
    country = metadata.countries.first
    movieDurationText = details.kind.isSeries
      ? ""
      : (metadata.durationSeconds.map(MediaHeroDisplay.formattedDuration) ?? "")
    qualityBadge = MediaHeroDisplay.qualityBadge(quality: metadata.quality)
    hasAC3 = metadata.hasAC3
    isSeries = details.kind.isSeries
    isThreeDimensional = details.kind == .threeD
    inWatchlist = details.isInWatchlist
    imdbRating = metadata.imdbRating
    kinopoiskRating = metadata.kinopoiskRating
    kinopubRating = metadata.kinopubRating
    malRating = metadata.malRating
    firstVideoWatchingTime = Int(details.videos.first?.watching.position ?? 0)
    firstVideoNumber = details.videos.first?.number
  }

  /// A copy with an overridden title (the franchise view shows the base anime name).
  func withTitle(_ title: String) -> MediaHeroDisplay {
    var copy = self
    copy.localizedTitle = title
    return copy
  }

  private static func genreLine(kind: MediaKind, genres: [String]) -> String {
    var parts: [String] = []
    if !kind.title.isEmpty { parts.append(kind.title) }
    parts.append(contentsOf: genres)
    return parts.joined(separator: " · ")
  }

  private static func qualityBadge(quality: Int) -> String? {
    switch quality {
    case let q where q >= 2160: return "4K"
    case let q where q >= 720: return "HD"
    default: return nil
    }
  }

  private static func formattedDuration(_ seconds: TimeInterval) -> String {
    let formatter = DateComponentsFormatter()
    formatter.allowedUnits = [.hour, .minute, .second]
    formatter.unitsStyle = .positional
    return formatter.string(from: seconds) ?? ""
  }
}
