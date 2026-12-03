import Foundation
import PTVDomain
import PTVUI

#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Empty by default; layout previews opt into deterministic bundled media.
struct SearchRepositoryStub: SearchRepository {
  let showsPlaceholders: Bool

  init(showsPlaceholders: Bool = false) { self.showsPlaceholders = showsPlaceholders }

  func search(query: String, field: SearchField, page: Int?) async throws -> Page<MediaSummary> {
    let items = showsPlaceholders ? LayoutPreviewMedia.summaries : []
    return Page(items: items, total: items.count, current: 1, perPage: items.count)
  }

  func filter(_ query: CatalogQuery, page: Int?) async throws -> Page<MediaSummary> {
    let items = showsPlaceholders ? LayoutPreviewMedia.summaries : []
    return Page(items: items, total: items.count, current: 1, perPage: items.count)
  }

  func genres() async throws -> [Genre] {
    showsPlaceholders ? LayoutPreviewMedia.genres : []
  }
}

struct CatalogRepositoryStub: CatalogRepository {
  let showsPlaceholders: Bool

  init(showsPlaceholders: Bool = false) { self.showsPlaceholders = showsPlaceholders }

  func mediaSummaries(query: MediaQuery, forceRefresh: Bool) async throws -> CatalogPage<MediaSummary> {
    let items = showsPlaceholders ? LayoutPreviewMedia.summaries : []
    return CatalogPage(items: items, offset: query.offset, total: items.count, hasMore: false)
  }

  func mediaDetails(contentID: ContentID) async throws -> MediaDetails {
    throw MediaError.notFound(contentID)
  }
}

struct HistoryRepositoryStub: HistoryRepository {
  let showsPlaceholders: Bool

  init(showsPlaceholders: Bool = false) { self.showsPlaceholders = showsPlaceholders }

  func history(page: Int?) async throws -> HistoryPage {
    let entries = showsPlaceholders ? LayoutPreviewMedia.history : []
    return HistoryPage(entries: entries, total: entries.count, current: 1, perPage: entries.count)
  }

  func clear(_ entry: HistoryEntry) async throws {}
}

struct BookmarkItemsRepositoryStub: BookmarkFolderItemsRepository {
  func items(in folderID: BookmarkFolderID) async throws -> [MediaSummary] { [] }
}

struct WatchingRepositoryStub: WatchingRepository {
  let showsPlaceholders: Bool

  init(showsPlaceholders: Bool = false) { self.showsPlaceholders = showsPlaceholders }

  func serials() async throws -> [WatchingEntry] {
    showsPlaceholders ? LayoutPreviewMedia.watching : []
  }

  func movies() async throws -> [WatchingEntry] { [] }
}

struct HomeFeedRepositoryStub: HomeFeedRepository {
  let showsPlaceholders: Bool

  init(showsPlaceholders: Bool = false) { self.showsPlaceholders = showsPlaceholders }

  func home(forceRefresh: Bool) async throws -> HomeFeed {
    showsPlaceholders ? LayoutPreviewMedia.home : HomeFeed(shelves: [], hero: [])
  }
}

enum LayoutPreviewContent {
  static let playerBackdropURL = URL(string: "https://preview.local/preview_backdrop_03")

  static var playerItem: PlaybackItem? {
    guard let provider = ProviderID(rawValue: "ui.layout-preview"),
          let contentID = ContentID(provider: provider, rawValue: "player")
    else { return nil }
    return PlaybackItem(
      contentID: contentID,
      transportID: 1,
      episodeID: nil,
      episodeNumber: nil,
      seasonNumber: nil,
      title: "Красная орбита",
      subtitle: "Red Orbit",
      files: [],
      trailerURL: nil,
      isThreeDimensional: false)
  }
}

struct PreviewAssetImageLoader: KinoImageLoading {
  @MainActor
  func cachedImage(for url: URL) -> KinoPlatformImage? {
    guard url.scheme == "asset" || url.host == "preview.local" else { return nil }
#if canImport(AppKit)
    return NSImage(named: NSImage.Name(url.lastPathComponent))
#else
    return UIImage(named: url.lastPathComponent)
#endif
  }

  @MainActor
  func image(for url: URL) async -> KinoPlatformImage? {
    cachedImage(for: url)
  }
}

private enum LayoutPreviewMedia {
  nonisolated private static let fixture: LayoutPreviewFixture = {
    guard let url = Bundle.main.url(forResource: "LayoutPreviewMedia", withExtension: "json"),
          let data = try? Data(contentsOf: url),
          let fixture = try? JSONDecoder().decode(LayoutPreviewFixture.self, from: data)
    else { return LayoutPreviewFixture(genres: [], media: []) }
    return fixture
  }()

  nonisolated static let genres = fixture.genres.compactMap { Genre(id: $0.id, title: $0.title) }

  nonisolated static let summaries: [MediaSummary] = fixture.media.enumerated().compactMap { offset, media in
    guard let provider = ProviderID(rawValue: "ui.layout-preview"),
          let id = ContentID(provider: provider, rawValue: "media-\(offset + 1)")
    else { return nil }
    let mediaGenres = media.genreIDs.compactMap { genreID in genres.first { $0.id == genreID } }
    let poster = assetURL(media.poster)
    return MediaSummary(
      id: id,
      title: media.title,
      year: media.year,
      type: media.type,
      cast: media.cast,
      director: media.director,
      genres: mediaGenres,
      posters: PosterSet(small: poster, medium: poster),
      kinopoiskRating: media.kinopoiskRating,
      imdbRating: media.imdbRating)
  }

  nonisolated static let home = HomeFeed(
    shelves: [
      HomeShelf(title: "New Movies", items: summaries, ranked: false, category: .movie),
      HomeShelf(title: "New Series", items: Array(summaries.dropFirst(3)), ranked: false, category: .serial),
      HomeShelf(title: "Popular", items: Array(summaries.reversed()), ranked: true),
    ],
    hero: Array(summaries.prefix(3)).enumerated().map { offset, item in
      let media = fixture.media[offset]
      return HomeHeroItem(
        contentID: item.id,
        kind: item.kind,
        localizedTitle: item.localizedTitle,
        posterURL: media.backdrop.flatMap { URL(string: assetURL($0)) },
        genres: item.genres.map(\.title),
        plot: media.plot,
        imdbRating: item.imdbRating,
        kinopoiskRating: item.kinopoiskRating)
    })

  nonisolated static let watching = summaries.prefix(8).map {
    WatchingEntry(
      contentID: $0.id,
      kind: .serial,
      localizedTitle: $0.localizedTitle,
      originalTitle: $0.originalTitle,
      posterURL: URL(string: $0.posters.medium),
      totalEpisodes: 12,
      watchedEpisodes: 5,
      newCount: 2)
  }

  nonisolated static let history = summaries.prefix(8).enumerated().map { index, item in
    HistoryEntry(
      contentID: item.id,
      kind: item.kind,
      localizedTitle: item.localizedTitle,
      originalTitle: item.originalTitle,
      posterURL: URL(string: item.posters.medium),
      lastSeen: Date(timeIntervalSince1970: 1_700_000_000 - Double(index * 3600)),
      episodeSubtitle: item.kind.isSeries ? "Season 1 · Episode \(index + 1)" : nil,
      mediaID: index + 1)
  }

  nonisolated private static func assetURL(_ name: String) -> String {
    "asset:///\(name)"
  }
}

nonisolated private struct LayoutPreviewFixture: Decodable, Sendable {
  let genres: [FixtureGenre]
  let media: [FixtureMedia]
}

nonisolated private struct FixtureGenre: Decodable, Sendable {
  let id: Int
  let title: String
}

nonisolated private struct FixtureMedia: Decodable, Sendable {
  let title: String
  let year: Int
  let type: String
  let cast: String
  let director: String
  let genreIDs: [Int]
  let poster: String
  let backdrop: String?
  let plot: String?
  let kinopoiskRating: Double?
  let imdbRating: Double?
}
