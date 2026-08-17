//
//  IMDbTitleID.swift
//  KinoPubAppleClient
//
//  Formats an internal IMDb id as the `tconst` the IMDb GraphQL API expects.
//

import Foundation

/// Builds the `tconst` (`tt0096697`) that IMDb's GraphQL `title(id:)` takes.
///
/// Internally an IMDb id is carried as bare digits, but the two sources disagree on padding:
/// `IMDbSearchProvider` strips the `tt` off an API id and keeps its zeros (`0096697`), while the
/// kino.pub mapper stringifies a JSON *integer* (`96697`). Concatenating the raw value onto `tt`
/// therefore produced `tt96697` for every title with a short id, and IMDb answers those with
/// `data.title: null` — no stills, credits, trailer, or episode ratings, silently.
///
/// Short ids belong to older titles, which is why this looked like a paging bug: the long-running
/// series that need pagination (The Simpsons `tt0096697`, One Piece `tt0388629`) are exactly the
/// ones whose ids are zero-padded.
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
