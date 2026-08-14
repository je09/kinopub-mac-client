//
//  MediaRecommendationsLoader.swift
//  KinoPubAppleClient
//
//  Loads the supplementary recommendation shelves for a media detail page: "Related",
//  "More from director" and "More with actor". Owns its own state so one shelf's failure
//  never drags the rest of the page into a global error or indefinite skeleton.
//

import Foundation
import KinoPubDomain

/// Recommendations for a single media item (related + people shelves). Independently loadable:
/// each shelf publishes its own loaded flag so the page can reserve skeleton space per shelf.
@MainActor
final class MediaRecommendationsLoader: ObservableObject {

  @Published private(set) var relatedItems: [MediaSummary] = []
  /// "More from this director" / "More with this actor" shelves (via /v1/items?director=/cast=).
  @Published private(set) var moreFromDirector: [MediaSummary] = []
  @Published private(set) var moreWithActor: [MediaSummary] = []
  // Per-shelf "finished loading" flags so the view can reserve space with a skeleton shelf while a
  // dynamically-loaded block is in flight, then swap content in place (or collapse).
  @Published private(set) var relatedLoaded: Bool = false
  @Published private(set) var moreFromLoaded: Bool = false
  @Published private(set) var moreWithLoaded: Bool = false

  private let searchRepository: any SearchRepository
  private let errorHandler: ErrorHandler
  private var relatedTask: Task<Void, Never>?
  private var directorTask: Task<Void, Never>?
  private var actorTask: Task<Void, Never>?

  init(searchRepository: any SearchRepository, errorHandler: ErrorHandler) {
    self.searchRepository = searchRepository
    self.errorHandler = errorHandler
  }

  deinit {
    relatedTask?.cancel()
    directorTask?.cancel()
    actorTask?.cancel()
  }

  /// Loads items similar to the current one (same primary genre & content type)
  /// using the catalog filter endpoint. Errors are surfaced but never fatal.
  func loadRelated(for item: MediaSummary) {
    relatedTask?.cancel()
    relatedLoaded = false
    let searchRepository = searchRepository
    let errorHandler = errorHandler
    relatedTask = Task { [weak self] in
      do {
        let query = CatalogQuery(
          kind: item.isSeries ? .serial : .movie,
          genreID: item.genres.first?.id)
        let response = try await searchRepository.filter(query, page: nil)
        guard !Task.isCancelled else { return }
        self?.relatedItems = response.items
          .filter { $0.id != item.id }
          .prefix(15)
          .map { $0 }
      } catch is CancellationError {
        return
      } catch {
        guard !Task.isCancelled else { return }
        errorHandler.setError(error)
      }
      self?.relatedLoaded = true
    }
  }

  /// "More from director" / "More with actor" shelves, mirroring the web detail page. Best-effort:
  /// a failure just leaves the shelf empty (no error banner).
  func loadPeopleShelves(for item: MediaSummary, director: String?, actor: String?) {
    let kind: CatalogQuery.ContentKind = item.isSeries ? .serial : .movie
    directorTask?.cancel()
    if let director {
      moreFromLoaded = false
      let searchRepository = searchRepository
      directorTask = Task { [weak self] in
        let query = CatalogQuery(kind: kind, sort: .ratingDescending, director: director)
        let response = try? await searchRepository.filter(query, page: nil)
        guard !Task.isCancelled else { return }
        if let response {
          self?.moreFromDirector = response.items.filter { $0.id != item.id }.prefix(15).map { $0 }
        }
        self?.moreFromLoaded = true
      }
    } else {
      moreFromLoaded = true
    }

    actorTask?.cancel()
    if let actor {
      moreWithLoaded = false
      let searchRepository = searchRepository
      actorTask = Task { [weak self] in
        let query = CatalogQuery(kind: kind, sort: .ratingDescending, cast: actor)
        let response = try? await searchRepository.filter(query, page: nil)
        guard !Task.isCancelled else { return }
        if let response {
          self?.moreWithActor = response.items.filter { $0.id != item.id }.prefix(15).map { $0 }
        }
        self?.moreWithLoaded = true
      }
    } else {
      moreWithLoaded = true
    }
  }
}
