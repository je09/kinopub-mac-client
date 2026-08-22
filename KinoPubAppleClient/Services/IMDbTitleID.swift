//
//  IMDbTitleID.swift
//  KinoPubAppleClient
//
//  Formats an internal IMDb id as the `tconst` the IMDb GraphQL API expects.
//

import Foundation

/// Builds the `tconst` (`tt0096697`) that IMDb's GraphQL `title(id:)` takes.
///
/// The two sources disagree on padding: `IMDbSearchProvider` keeps its zeros (`0096697`),
/// while the kino.pub mapper stringifies a JSON integer (`96697`). Concatenating the raw
/// digits produces an invalid short tconst and IMDb answers `data.title: null`, silently
/// dropping stills, credits, trailer, and episode ratings.
nonisolated enum IMDbTitleID {

  /// IMDb pads `tconst`s to at least 7 digits; ids that are already longer are left alone.
  private static let minimumDigits = 7

  /// `"96697"`, `"0096697"` and `"tt0096697"` all format to `"tt0096697"`.
  static func tconst(_ imdbID: String) -> String {
    let digits = imdbID.hasPrefix("tt") ? String(imdbID.dropFirst(2)) : imdbID
    let padding = max(0, minimumDigits - digits.count)
    return "tt" + String(repeating: "0", count: padding) + digits
  }
}
