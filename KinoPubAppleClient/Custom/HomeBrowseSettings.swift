import SwiftUI

enum HomeRatingSource: String, CaseIterable, Identifiable {
  case imdb
  case kinopoisk

  var id: Self { self }
  var title: String { self == .imdb ? "IMDb" : "Kinopoisk" }
}

/// App-scoped Home preferences shared by Settings and the cached Home model.
@MainActor
final class HomeBrowseSettings: ObservableObject {
  private static let ratingSourceKey = "home.ratingSource"
  private let defaults: UserDefaults

  @Published var ratingSource: HomeRatingSource {
    didSet { defaults.set(ratingSource.rawValue, forKey: Self.ratingSourceKey) }
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    ratingSource = defaults.string(forKey: Self.ratingSourceKey)
      .flatMap(HomeRatingSource.init(rawValue:)) ?? .imdb
  }
}
