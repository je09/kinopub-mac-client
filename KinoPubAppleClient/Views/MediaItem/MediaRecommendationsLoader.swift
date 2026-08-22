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
  /// "More from this director" / "More with this actor" shelves.
  @Published private(set) var moreFromDirector: [MediaSummary] = []
  @Published private(set) var moreWithActor: [MediaSummary] = []
  // Per-shelf "finished loading" flags so the view can reserve space with a skeleton shelf while a
  // dynamically-loaded block is in flight, then swap content in place (or collapse).
  @Published private(set) var relatedLoaded: Bool = false
  @Published private(set) var moreFromLoaded: Bool = false
  @Published private(set) var moreWithLoaded: Bool = false

  private let repository: any RecommendationRepository
  private let errorHandler: ErrorHandler
  private var relatedTask: Task<Void, Never>?
  private var directorTask: Task<Void, Never>?
  private var actorTask: Task<Void, Never>?

  /// The provider's own recommendation semantics (kino.pub genre/director/cast; Anime365 its
  /// catalog, no person search) are injected at composition.
  init(repository: any RecommendationRepository, errorHandler: ErrorHandler) {
    self.repository = repository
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
    let repository = repository
    let errorHandler = errorHandler
    relatedTask = Task { [weak self] in
      do {
        let items = try await repository.related(to: item)
        guard !Task.isCancelled else { return }
        self?.relatedItems = items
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
    directorTask?.cancel()
    actorTask?.cancel()
    if director != nil {
      moreFromLoaded = false
      let repository = repository
      let item = item
      directorTask = Task { [weak self] in
        do {
          let people = try await repository.moreLike(item: item, director: director, actor: nil)
          guard !Task.isCancelled else { return }
          self?.moreFromDirector = people.director
        } catch is CancellationError {
          return
        } catch {
          guard !Task.isCancelled else { return }
        }
        self?.moreFromLoaded = true
      }
    } else {
      moreFromLoaded = true
    }

    if actor != nil {
      moreWithLoaded = false
      let repository = repository
      let item = item
      actorTask = Task { [weak self] in
        do {
          let people = try await repository.moreLike(item: item, director: nil, actor: actor)
          guard !Task.isCancelled else { return }
          self?.moreWithActor = people.actor
        } catch is CancellationError {
          return
        } catch {
          guard !Task.isCancelled else { return }
        }
        self?.moreWithLoaded = true
      }
    } else {
      moreWithLoaded = true
    }
  }
}
