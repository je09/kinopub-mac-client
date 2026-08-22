//
//  MediaContentSections.swift
//  KinoPubAppleClient
//
//  Secondary shelves of the media detail page: trailers, related, people shelves, cast & crew,
//  description and comments. Render-only; state comes from `MediaItemModel` and its loaders.
//

import SwiftUI
import KinoPubDomain
import KinoPubUI

// MARK: - Related

/// "Related" shelf (same genre & content type). Skeleton until the recommendations loader settles.
struct MediaRelatedSection: View {
  let model: MediaItemModel
  @ObservedObject private var recommendations: MediaRecommendationsLoader

  init(model: MediaItemModel) {
    self.model = model
    _recommendations = ObservedObject(wrappedValue: model.recommendations)
  }

  @ViewBuilder
  var body: some View {
    if !recommendations.relatedItems.isEmpty {
      MediaShelf(
        title: "Related".localized,
        headerValue: Route.mediaSummaries(recommendations.relatedItems, "Related".localized)
      ) {
        ForEach(recommendations.relatedItems) { item in
          NavigationLink(value: Route.content(item.id)) {
            PosterCard(media: item)
          }
          .buttonStyle(.plain)
        }
      }
    } else if model.itemLoaded && !recommendations.relatedLoaded {
      skeletonPosterShelf("Related".localized)
    }
  }

  private func skeletonPosterShelf(_ title: String) -> some View {
    MediaShelf(title: title, showsChevron: false) {
      ForEach(0..<6, id: \.self) { _ in PosterCard.placeholder() }
    }
  }
}

// MARK: - More from director / with actor

/// "More from this director" / "More with this actor" shelves.
struct MediaPeopleShelvesSection: View {
  let model: MediaItemModel
  @ObservedObject private var recommendations: MediaRecommendationsLoader

  init(model: MediaItemModel) {
    self.model = model
    _recommendations = ObservedObject(wrappedValue: model.recommendations)
  }

  @ViewBuilder
  var body: some View {
    if let director = model.primaryDirector {
      if !recommendations.moreFromDirector.isEmpty {
        peopleShelf(
          String.localizedStringWithFormat("More from %@".localized, director),
          items: recommendations.moreFromDirector,
          headerValue: Route.personSearch(director, "director", director))
      } else if !recommendations.moreFromLoaded {
        skeletonPosterShelf(
          String.localizedStringWithFormat("More from %@".localized, director))
      }
    }

    if let actor = model.primaryActor {
      if !recommendations.moreWithActor.isEmpty {
        peopleShelf(
          String.localizedStringWithFormat("More with %@".localized, actor),
          items: recommendations.moreWithActor,
          headerValue: Route.personSearch(actor, "cast", actor))
      } else if !recommendations.moreWithLoaded {
        skeletonPosterShelf(
          String.localizedStringWithFormat("More with %@".localized, actor))
      }
    }
  }

  @ViewBuilder
  private func peopleShelf(_ title: String, items: [MediaSummary], headerValue: (any Hashable)? = nil) -> some View {
    if !items.isEmpty {
      MediaShelf(title: title, headerValue: headerValue) {
        ForEach(items) { item in
          NavigationLink(value: Route.content(item.id)) {
            PosterCard(media: item)
              .overlay(alignment: .topTrailing) { MediaCardStatusBadge(summary: item) }
          }
          .buttonStyle(.plain)
        }
      }
    }
  }

  private func skeletonPosterShelf(_ title: String) -> some View {
    MediaShelf(title: title, showsChevron: false) {
      ForEach(0..<6, id: \.self) { _ in PosterCard.placeholder() }
    }
  }
}
