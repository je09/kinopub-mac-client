//
//  SearchModel.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.06.2026.
//

import Foundation
import KinoPubDomain
import OSLog
import KinoPubLogging
import KinoPubUI

/// Search result scope, mirroring the kino.pub web tabs: All / Titles / Actors / Directors.
enum SearchScope: String, CaseIterable, Identifiable {
  case all
  case title
  case cast
  case director

  var id: String { rawValue }

  var title: String {
    switch self {
    case .all: return "All"
    case .title: return "Titles"
    case .cast: return "Actors"
    case .director: return "Directors"
    }
  }
}

@MainActor
class SearchModel: ObservableObject {

  private static let recentSearchesLimit = 12

  private let errorHandler: ErrorHandler
  private let repository: any SearchRepository
  private let recentsRepository: any RecentSearchRepository

  @Published public var query: String = "" {
    didSet { scheduleDebouncedSearch() }
  }
  /// Single-field result list used by the person-search screen (paginated). The main search bar
  /// uses the per-scope buckets below instead.
  @Published public var results: [MediaSummary] = []
  /// Pagination for the current results query; drives load-more.
  private var pagination: Page<MediaSummary>?
  /// The query that the current `pagination`/`results` belong to.
  private var pagedQuery: String = ""

  // Main search bar: kino.pub-style scoped results (Titles / Actors / Directors) with counts.
  @Published public var titleResults: [MediaSummary] = []
  @Published public var castResults: [MediaSummary] = []
  @Published public var directorResults: [MediaSummary] = []
  @Published public var scope: SearchScope = .all

  /// Deduplicated union across all three scopes (skeletons excluded), for the "All" tab.
  public var allResults: [MediaSummary] {
    var seen = Set<ContentID>()
    var out: [MediaSummary] = []
    for item in titleResults + castResults + directorResults
    where !item.isSkeleton && seen.insert(item.id).inserted {
      out.append(item)
    }
    return out
  }

  public func results(for scope: SearchScope) -> [MediaSummary] {
    switch scope {
    case .all: return allResults
    case .title: return titleResults
    case .cast: return castResults
    case .director: return directorResults
    }
  }

  public func count(for scope: SearchScope) -> Int {
    results(for: scope).filter { !$0.isSkeleton }.count
  }

  // MARK: - Apple-TV-style section buckets (committed search)

  /// Movies bucket (everything that isn't a series), preserving relevance order.
  public var movieResults: [MediaSummary] { allResults.filter { !$0.isSeries } }
  /// TV Shows bucket (series), preserving relevance order.
  public var tvResults: [MediaSummary] { allResults.filter { $0.isSeries } }
  /// The strongest matches across all buckets (title matches first) for the "Top Results" row.
  public var topResults: [MediaSummary] { Array(allResults.prefix(6)) }

  /// People surfaced when the query matches an actor/director field. kino.pub returns films (not
  /// person entities), so we recover the person's CANONICAL name from the matched films' cast/
  /// director field (correct casing/spelling) — important so the avatar CDN lookup (md5 of the name)
  /// actually resolves, and so the displayed name looks right. Tapping a circle opens their films.
  public var people: [PersonSearchResult] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard q.count >= 3 else { return [] }

    let actors = rankedNames(query: q, field: "cast", in: castResults)
    let directors = rankedNames(query: q, field: "director", in: directorResults)
    let directorKeys = Set(directors.map { $0.lowercased() })

    var result: [PersonSearchResult] = []
    var seen = Set<String>()
    // Actors first (usually the larger, more relevant set); flag dual-role where the same name also
    // directs. Then any directors not already listed.
    for name in actors {
      let key = name.lowercased()
      guard seen.insert(key).inserted else { continue }
      if let person = PersonSearchResult(name: name, isActor: true, isDirector: directorKeys.contains(key)) {
        result.append(person)
      }
    }
    for name in directors where !seen.contains(name.lowercased()) {
      seen.insert(name.lowercased())
      if let person = PersonSearchResult(name: name, isActor: false, isDirector: true) {
        result.append(person)
      }
    }
    return result
  }

  /// Distinct person names (canonical casing as stored by kino.pub) that match the query inside the
  /// items' cast/director field, ordered by how many matched titles credit them (most prolific
  /// first). kino.pub returns films, not person entities, so we mine the credits — e.g. query "джеки"
  /// → ["Джеки Чан", "Джеки Уивер", …].
  private func rankedNames(query q: String, field: String, in items: [MediaSummary]) -> [String] {
    var order: [String] = []  // first-seen order of lowercased keys
    var canonical: [String: String] = [:]
    var counts: [String: Int] = [:]
    for item in items where !item.isSkeleton {
      let raw = field == "director" ? item.director : item.cast
      for piece in raw.split(separator: ",") {
        let name = piece.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.lowercased().contains(q) else { continue }
        let key = name.lowercased()
        if canonical[key] == nil { canonical[key] = name; order.append(key) }
        counts[key, default: 0] += 1
      }
    }
    return order.sorted { (counts[$0] ?? 0) > (counts[$1] ?? 0) }.map { canonical[$0] ?? $0 }
  }

  /// Scopes whose latest request failed while others succeeded. The UI shows a subtle
  /// partial-failure hint instead of silently dropping a whole tab (Phase 5: partial scope failures).
  @Published private(set) public var failedScopes: Set<SearchScope> = []

  @Published public var genres: [Genre] = []
  var browseGenres: [Genre] {
    let genresByID = Dictionary(uniqueKeysWithValues: genres.map { ($0.id, $0) })
    return AppleTVBrowseArtwork.browseGenreIDs.compactMap { id in
      genresByID[id] ?? Self.curatedBrowseGenresByID[id]
    }
  }

  private static let curatedBrowseGenresByID: [Int: Genre] = Dictionary(
    uniqueKeysWithValues: [
      (2, "Action"), (1, "Comedy"), (9, "Drama"), (7, "Thriller"),
      (12, "Horror"), (4, "Sci-Fi"), (5, "Fantasy"), (8, "Adventure"),
      (17, "Crime"), (13, "Mystery"), (10, "Romance"), (6, "Family"),
      (23, "Animation"), (25, "Anime"), (3, "Biography"), (15, "War"),
      (18, "History"), (24, "Documentary"), (19, "Musical"), (20, "Sport"),
      (101, "Stand-up"), (14, "Western")
    ].compactMap { id, title in Genre(id: id, title: title).map { (id, $0) } })
  @Published public var genrePosters: [Int: String] = [:]
  @Published public var recentItems: [RecentSearchItem] = []
  @Published public var searching: Bool = false
  @Published public var browseLoading: Bool = false

  /// Optional search field ("cast" for actor, "director"); when set, results
  /// are searched against that field instead of the default title match.
  private var searchField: SearchField?

  /// The query value that was last applied as a person-search preset. Used to
  /// distinguish a programmatic preset from a manual edit of the search bar.
  private var presetQuery: String?
  private var searchTask: Task<Void, Never>?
  /// Debounce generation for manual query edits; cancelled on preset/teardown so only one
  /// debounce+search pipeline exists at a time.
  private var debounceTask: Task<Void, Never>?
  private var isLoadingMore = false

  init(
    repository: any SearchRepository,
    recentsRepository: any RecentSearchRepository,
    errorHandler: ErrorHandler
  ) {
    self.repository = repository
    self.recentsRepository = recentsRepository
    self.errorHandler = errorHandler
    self.recentItems = recentsRepository.load()
  }

  deinit {
    debounceTask?.cancel()
    searchTask?.cancel()
  }

  // MARK: - Search

  /// Single debounce + task-owned search pipeline for manual query edits. Combine-free: the view
  /// writes `query`, the store owns the debounce and the search task, and cancels the previous
  /// generation before starting a new one.
  private func scheduleDebouncedSearch() {
    debounceTask?.cancel()
    debounceTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(0.5))
      guard !Task.isCancelled, let self else { return }
      // The programmatic preset (person search) already ran the search in preset();
      // skip here to avoid a second skeleton flash.
      if self.query == self.presetQuery {
        return
      }
      // A manual edit of the search bar resets any preset person-search field
      // (so typing a regular title query searches by title again).
      self.searchField = nil
      self.presetQuery = nil
      self.searchTask?.cancel()
      self.searchTask = Task { await self.performSearch(query: self.query) }
    }
  }

  /// Presets a person search (actor/director). The query runs immediately against the given
  /// `field`. Used by the standalone person-search screen, which renders the single `results` list.
  func preset(query: String, field: SearchField?) {
    presetQuery = query
    self.query = query
    debounceTask?.cancel()
    searchTask?.cancel()
    searchTask = Task { await performFieldSearch(query: query, field: field) }
  }

  /// Main search bar: query Titles / Actors / Directors at once so the UI can show tabs with
  /// per-scope counts (like the kino.pub web search).
  func performSearch(query: String) async {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    // kino.pub's search needs at least 3 characters; below that we keep the live suggestions only
    // and don't hit the API (avoids empty/erroring requests on every keystroke).
    guard trimmed.count >= 3 else {
      titleResults = []
      castResults = []
      directorResults = []
      failedScopes = []
      pagedQuery = ""
      searching = false
      return
    }

    searching = true
    pagedQuery = trimmed
    failedScopes = []
    titleResults = MediaSummary.skeletonMock()
    castResults = []
    directorResults = []

    // The repository routes cast/director to the reliable cast=/director= FILTER (the
    // search?field=cast full-text match misses most actors/directors).
    async let titles = repository.search(query: trimmed, field: .title, page: nil)
    async let cast = repository.search(query: trimmed, field: .cast, page: nil)
    async let directors = repository.search(query: trimmed, field: .director, page: nil)

    // Each scope resolves independently: a failing scope becomes a recorded partial failure
    // instead of silently collapsing into an empty tab.
    var failures: Set<SearchScope> = []
    let t: [MediaSummary]
    let c: [MediaSummary]
    let d: [MediaSummary]
    do {
      t = try await titles.items
    } catch {
      failures.insert(.title)
      t = []
    }
    do {
      c = try await cast.items
    } catch {
      failures.insert(.cast)
      c = []
    }
    do {
      d = try await directors.items
    } catch {
      failures.insert(.director)
      d = []
    }

    // Ignore stale/cancelled responses if the query changed while requests were in flight.
    guard !Task.isCancelled, trimmed == pagedQuery else { return }
    titleResults = t
    castResults = c
    directorResults = d
    failedScopes = failures

    // If the current tab has nothing but another does, jump to the richest one (e.g. a pure actor
    // name has 0 titles but many "Actors" hits — show that tab, as the web does).
    if results(for: scope).isEmpty {
      if let best = [SearchScope.title, .cast, .director].max(by: { count(for: $0) < count(for: $1) }),
         count(for: best) > 0
      {
        scope = best
      }
    }
    searching = false
  }

  /// Single-field search (Titles only, or a person field) feeding the paginated `results` list.
  func performFieldSearch(query: String, field: SearchField?) async {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    searchField = field
    guard !trimmed.isEmpty else {
      results = []
      pagination = nil
      pagedQuery = ""
      searching = false
      return
    }

    searching = true
    results = MediaSummary.skeletonMock()
    pagination = nil
    pagedQuery = trimmed

    do {
      let data = try await repository.search(query: trimmed, field: field ?? .title, page: nil)
      guard trimmed == pagedQuery, !Task.isCancelled else { return }
      results = data.items
      pagination = data
    } catch {
      guard !Task.isCancelled, trimmed == pagedQuery, !error.isCancellationError else { return }
      Logger.app.debug("search error: \(error)")
      results = []
      pagination = nil
      errorHandler.setError(error)
    }
    guard trimmed == pagedQuery else { return }
    searching = false
  }

  /// Loads the next page when the last result becomes visible (mirrors
  /// `MediaCatalog.loadMoreContent`). Keeps it simple: no separate loading flag.
  func loadMoreContent(after item: MediaSummary) {
    guard let pagination, pagination.hasMore, !isLoadingMore else { return }
    guard let last = results.last, last.id == item.id, !item.isSkeleton else { return }

    isLoadingMore = true
    let nextPage = pagination.nextPage
    let trimmed = pagedQuery
    let field = searchField
    Task {
      defer { isLoadingMore = false }
      do {
        let data = try await repository.search(query: trimmed, field: field ?? .title, page: nextPage)
        // Guard against a query change while the page was in flight.
        guard pagedQuery == trimmed else { return }
        results.append(contentsOf: data.items)
        self.pagination = data
      } catch {
        Logger.app.debug("search load-more error: \(error)")
      }
    }
  }

  // MARK: - Recent searches

  /// Records an opened result so it appears in "Recent" (mirrors the Apple TV app, which lists
  /// recently opened titles with their artwork rather than raw query strings).
  func recordRecent(_ item: MediaSummary) {
    let subtitle = item.typeTitle.isEmpty ? item.type.capitalized : item.typeTitle
    let recent = RecentSearchItem(
      id: item.id,
      title: item.localizedTitle,
      subtitle: subtitle,
      poster: item.posters.medium)
    var updated = recentItems.filter { $0.id != recent.id }
    updated.insert(recent, at: 0)
    updated = Array(updated.prefix(Self.recentSearchesLimit))
    recentItems = updated
    recentsRepository.save(updated)
  }

  func clearRecents() {
    recentItems = []
    recentsRepository.clear()
  }

  // MARK: - Browse / genres

  func loadGenres(previewLimit: Int? = nil) async {
    guard genres.isEmpty else { return }
    browseLoading = true
    do {
      genres = try await repository.genres()
    } catch {
      // Browse genres are supplementary (cards fall back to a gradient), so a failure here
      // must not throw a backend-error banner over the search screen on open.
      Logger.app.debug("fetch genres error: \(error)")
    }
    browseLoading = false
    // Genres render immediately; representative posters fill in asynchronously.
    Task { await loadGenrePosters(limit: previewLimit) }
  }

  /// Loads one representative poster per genre (top-rated movie in that genre) so the Browse
  /// cards show real artwork instead of a flat gradient. Requests are bounded so we don't fire
  /// 20+ at once; failures are ignored and that genre simply falls back to the gradient.
  private func loadGenrePosters(limit: Int?) async {
    let candidates = limit.map { Array(browseGenres.prefix($0)) } ?? browseGenres
    let genresToLoad = candidates.filter { genrePosters[$0.id] == nil }
    guard !genresToLoad.isEmpty else { return }

    let maxConcurrent = 4
    let repository = repository

    await withTaskGroup(of: (Int, String?).self) { group in
      var iterator = genresToLoad.makeIterator()
      var inFlight = 0

      func addTask(for genre: Genre) {
        group.addTask {
          let query = CatalogQuery(kind: .movie, genreID: genre.id, sort: .ratingDescending)
          guard let data = try? await repository.filter(query, page: nil),
                let first = data.items.first
          else {
            return (genre.id, nil)
          }
          return (genre.id, first.posters.wide ?? first.posters.medium)
        }
      }

      // Prime the group up to the concurrency cap.
      while inFlight < maxConcurrent, let genre = iterator.next() {
        addTask(for: genre)
        inFlight += 1
      }

      // As each result arrives, publish it and start the next genre to keep the cap full.
      while let (id, poster) = await group.next() {
        if let poster, !poster.isEmpty {
          genrePosters[id] = poster
        }
        if let genre = iterator.next() {
          addTask(for: genre)
        }
      }
    }
  }

}

// MARK: - Skeleton placeholders

extension MediaSummary {
  /// Transient loading placeholders shown while a search is in flight. Replaced wholesale once the
  /// first page arrives, so placeholder ids never collide with real results.
  static func skeletonMock() -> [MediaSummary] {
    guard let placeholderProvider = ProviderID(rawValue: "ui.search.placeholder") else { return [] }
    return (1...15).compactMap { id in
      guard let contentID = ContentID(provider: placeholderProvider, rawValue: "skeleton-\(id)") else { return nil }
      return MediaSummary(
        id: contentID,
        title: "Loading",
        year: 0,
        type: "movie",
        cast: "",
        director: "",
        genres: [],
        posters: PosterSet(small: "", medium: ""),
        isSkeleton: true
      )
    }
  }
}

// MARK: - Preview stub

/// Empty repository for SwiftUI previews (mirrors `VideoContentServiceMock`).
struct SearchRepositoryStub: SearchRepository {
  func search(query: String, field: SearchField, page: Int?) async throws -> Page<MediaSummary> {
    Page(items: [MediaSummary](), total: 0, current: 0, perPage: 0)
  }
  func filter(_ query: CatalogQuery, page: Int?) async throws -> Page<MediaSummary> {
    Page(items: [MediaSummary](), total: 0, current: 0, perPage: 0)
  }
  func genres() async throws -> [Genre] { [] }
}

/// Empty media-details repository for SwiftUI previews.
struct MediaDetailsRepositoryStub: MediaDetailsRepository {
  func details(for contentID: ContentID) async throws -> MediaDetails {
    throw MediaError.notFound(contentID)
  }
}

/// Empty catalog repository for SwiftUI previews.
struct CatalogRepositoryStub: CatalogRepository {
  func mediaSummaries(query: MediaQuery, forceRefresh: Bool) async throws -> CatalogPage<MediaSummary> {
    CatalogPage(items: [], offset: query.offset, total: 0, hasMore: false)
  }

  func mediaDetails(contentID: ContentID) async throws -> MediaDetails {
    throw MediaError.notFound(contentID)
  }
}

/// Empty history repository for SwiftUI previews.
struct HistoryRepositoryStub: HistoryRepository {
  func history(page: Int?) async throws -> HistoryPage {
    HistoryPage(entries: [], total: 0, current: 0, perPage: 0)
  }

  func clear(_ entry: HistoryEntry) async throws {}
}

/// Empty bookmark-items repository for SwiftUI previews.
struct BookmarkItemsRepositoryStub: BookmarkFolderItemsRepository {
  func items(in folderID: BookmarkFolderID) async throws -> [MediaSummary] { [] }
}

/// Empty watching repository for SwiftUI previews.
struct WatchingRepositoryStub: WatchingRepository {
  func serials() async throws -> [WatchingEntry] { [] }
  func movies() async throws -> [WatchingEntry] { [] }
}

/// Empty Home feed repository for SwiftUI previews.
struct HomeFeedRepositoryStub: HomeFeedRepository {
  func home(forceRefresh: Bool) async throws -> HomeFeed {
    HomeFeed(shelves: [], hero: [])
  }
}
