//
//  MediaDetailsModel.swift
//  KinoPubAppleClient
//
//  Provider-neutral media-details loader built on the Domain `MediaDetailsRepository` capability.
//  Exists as a transitional read model: the legacy `MediaItemModel` still owns full screen state,
//  but this model proves the Domain boundary and gives the detail screen a DTO-free entry point.
//

import Foundation
import KinoPubDomain

@MainActor
final class MediaDetailsModel: ObservableObject {
  enum State: Equatable {
    case idle
    case loading
    case loaded(MediaDetails)
    case failed(String)
  }

  let contentID: ContentID
  @Published private(set) var state: State = .idle

  private let repository: any MediaDetailsRepository
  private let errorHandler: ErrorHandler
  private var loadTask: Task<Void, Never>?

  init(
    contentID: ContentID,
    repository: any MediaDetailsRepository,
    errorHandler: ErrorHandler
  ) {
    self.contentID = contentID
    self.repository = repository
    self.errorHandler = errorHandler
  }

  deinit {
    loadTask?.cancel()
  }

  func load() {
    guard loadTask == nil else { return }
    state = .loading
    loadTask = Task { [weak self] in
      guard let self else { return }
      do {
        let details = try await self.repository.details(for: self.contentID)
        guard !Task.isCancelled else { return }
        self.state = .loaded(details)
      } catch is CancellationError {
        // Screen lifetime owns this task; nothing to present.
      } catch let error as MediaError {
        guard !Task.isCancelled else { return }
        self.state = .failed(Self.message(for: error))
        self.errorHandler.setError(error)
      } catch {
        guard !Task.isCancelled else { return }
        self.state = .failed(error.localizedDescription)
        self.errorHandler.setError(error)
      }
      self.loadTask = nil
    }
  }

  private static func message(for error: MediaError) -> String {
    switch error {
    case .notFound: return "Title not found".localized
    case .unavailable: return "Title is temporarily unavailable".localized
    case .subscriptionRequired: return "Subscription required".localized
    case .invalidContent: return "Invalid content".localized
    case .transport(.offline): return "You're offline".localized
    case .transport(.cancelled): return ""
    default: return "Something went wrong".localized
    }
  }
}
