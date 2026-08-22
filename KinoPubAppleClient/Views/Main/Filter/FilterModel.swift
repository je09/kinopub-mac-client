//
//  FilterModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 4.08.2023.
//

import Foundation
import SwiftUI
import KinoPubDomain
import OSLog
import KinoPubLogging

/// Video resolution thresholds (pixels of height) shared by the quality facets.
private enum VideoResolution {
  /// 720p and above counts as HD.
  static let hd: Int = 720
  /// 2160p counts as 4K.
  static let ultraHD: Int = 2160
}

@MainActor
class FilterModel: ObservableObject {

  /// The section's content kind. Set from the catalog and NOT user-editable
  /// (you can't switch type from inside a section — that was the bug).
  let kind: MediaKind

  private let contentService: VideoContentService

  @Published var genres: [Genre] = []
  @Published var countries: [Country] = []

  @Published var selectedGenre: Genre?
  @Published var selectedCountry: Country?

  @Published var yearFilterEnabled: Bool = false
  @Published var yearMin: Int = 1912
  @Published var yearMax: Int = 2026

  @Published var kinopoiskFilterEnabled: Bool = false
  @Published var kinopoiskMin: Double = 0

  @Published var imdbFilterEnabled: Bool = false
  @Published var imdbMin: Double = 0

  @Published var wantHD: Bool = false
  @Published var withoutHD: Bool = false
  @Published var want4K: Bool = false
  @Published var wantAC3: Bool = false

  /// The filter the sheet was opened with, so reopening reflects the applied state.
  private let initialFilter: MediaQuery?

  init(
    kind: MediaKind = .movie,
    contentService: VideoContentService,
    initialFilter: MediaQuery? = nil
  ) {
    self.kind = kind
    self.contentService = contentService
    self.initialFilter = initialFilter
    applyInitialScalars()
    Task { await loadOptions() }
  }

  /// Restores the non-list selections (year/ratings/quality) from the active filter so the sheet
  /// doesn't reset every time it's reopened.
  private func applyInitialScalars() {
    guard let filter = initialFilter else { return }
    if let year = filter.year {
      yearFilterEnabled = true
      let parts = year.split(separator: "-").compactMap { Int($0) }
      yearMin = parts.first ?? yearMin
      yearMax = parts.count > 1 ? parts[1] : (parts.first ?? yearMax)
    }
    if let kp = filter.kinopoiskMin, kp > 0 { kinopoiskFilterEnabled = true; kinopoiskMin = kp }
    if let imdb = filter.imdbMin, imdb > 0 { imdbFilterEnabled = true; imdbMin = imdb }
    wantHD = (filter.qualityMin ?? 0) >= VideoResolution.hd && (filter.qualityMin ?? 0) < VideoResolution.ultraHD
    want4K = (filter.qualityMin ?? 0) >= VideoResolution.ultraHD
    withoutHD = (filter.qualityMax ?? 0) <= VideoResolution.hd && filter.qualityMax != nil
    wantAC3 = filter.requiresAC3 == true
  }

  /// Loads genres (scoped to the section kind) and countries for the pickers.
  func loadOptions() async {
    do {
      let values = try await contentService.fetchGenres(
        type: KinoPubFilterMapping.mediaType(from: kind))
      genres = values.compactMap { Genre(id: $0.id, title: $0.title) }
    } catch {
      Logger.app.debug("filter: fetch genres error: \(error)")
    }
    do {
      let values = try await contentService.fetchCountries()
      countries = values.compactMap { KinoPubDomain.Country(id: $0.id, title: $0.title) }
    } catch {
      // Country options are optional; fall back to "Any" only.
      Logger.app.debug("filter: fetch countries error: \(error)")
    }
    // Now that the lists are loaded, restore the selected genre/country from the active filter.
    if let filter = initialFilter {
      if let genreID = filter.genre.flatMap(Int.init) {
        selectedGenre = genres.first { $0.id == genreID }
      }
      if let countryID = filter.country.flatMap(Int.init) {
        selectedCountry = countries.first { $0.id == countryID }
      }
    }
  }

  /// Builds the domain query reflecting the user's current selections.
  func makeQuery() -> MediaQuery {
    var year: String?
    if yearFilterEnabled {
      year = yearMin == yearMax ? "\(yearMin)" : "\(yearMin)-\(yearMax)"
    }
    return MediaQuery(
      kind: kind,
      genre: selectedGenre.map { "\($0.id)" },
      country: selectedCountry.map { "\($0.id)" },
      year: year,
      imdbMin: imdbFilterEnabled ? imdbMin : nil,
      kinopoiskMin: kinopoiskFilterEnabled ? kinopoiskMin : nil,
      qualityMin: qualityMinValue,
      qualityMax: withoutHD ? VideoResolution.hd : nil,
      requiresAC3: wantAC3 ? true : nil)
  }

  private var qualityMinValue: Int? {
    let min4K = want4K ? VideoResolution.ultraHD : 0
    let minHD = wantHD ? VideoResolution.hd : 0
    let value = max(min4K, minHD)
    return value > 0 ? value : nil
  }

  /// Resets selections to their defaults.
  func clear() {
    selectedGenre = nil
    selectedCountry = nil
    yearFilterEnabled = false
    yearMin = 1912
    yearMax = 2026
    kinopoiskFilterEnabled = false
    kinopoiskMin = 0
    imdbFilterEnabled = false
    imdbMin = 0
    wantHD = false
    withoutHD = false
    want4K = false
    wantAC3 = false
  }
}

// MARK: - Dropdown option enums (mirror the web filter)

/// Sort field for the catalog — mirrors the web "Сортировка" dropdown (suffix `-` = DESC).
enum SortOption: String, CaseIterable, Identifiable {
  case updated = "updated-"
  case created = "created-"
  case rating = "rating-"
  case views = "views-"
  case watchers = "watchers-"
  case kinopoisk = "kinopoisk_rating-"
  case imdb = "imdb_rating-"

  var id: String { rawValue }

  /// Localization key (resolved with `.localized`).
  var titleKey: String {
    switch self {
    case .updated: return "By update"
    case .created: return "Added"
    case .rating: return "By rating"
    case .views: return "By views"
    case .watchers: return "By watchers"
    case .kinopoisk: return "By Kinopoisk"
    case .imdb: return "By IMDb"
    }
  }
}
