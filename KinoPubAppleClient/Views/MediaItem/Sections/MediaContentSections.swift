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
            PosterCard(imageURL: item.posters.medium, title: item.localizedTitle, imdbRating: item.imdbRating, kinopoiskRating: item.kinopoiskRating, malRating: item.malRating)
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
            PosterCard(imageURL: item.posters.medium, title: item.localizedTitle, imdbRating: item.imdbRating, kinopoiskRating: item.kinopoiskRating, malRating: item.malRating)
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

// MARK: - Cast & Crew

/// Cast & crew shelf: richer Kinopoisk crew when available, else kino.pub plain names.
struct MediaCastCrewSection: View {
  @ObservedObject var model: MediaItemModel
  @Binding var showCastCrew: Bool

  @ViewBuilder
  var body: some View {
    // Prefer the richer Kinopoisk crew (photos + characters + English names) when available,
    // falling back to kino.pub's plain cast/director names.
    if !model.extras.staff.isEmpty {
      staffShelf
    } else {
      castNamesShelf
    }
  }

  private var staffShelf: some View {
    // Lead with a single main director, then the cast — seeing actors matters more than a long list
    // of every director/crew member (the full ordered list stays available in the modal).
    let staff = model.extras.staff
    let directors = staff.filter { $0.professionKey == "DIRECTOR" }
    let actors = staff.filter { $0.professionKey == "ACTOR" }
    let others = staff.filter { $0.professionKey != "DIRECTOR" && $0.professionKey != "ACTOR" }
    let ordered = Array(directors.prefix(1)) + actors + others
    let top = Array(ordered.prefix(14))
    return MediaShelf(
      title: "Cast & Crew".localized,
      showsChevron: staff.count > top.count,
      onHeaderTap: { showCastCrew = true }
    ) {
      ForEach(top) { member in
        facetLink(staffRoute(member)) {
          CastAvatarView(
            imageURL: member.posterUrl,
            name: member.displayName,
            role: staffRole(member))
        }
      }
    }
  }

  @ViewBuilder
  private var castNamesShelf: some View {
    // Just the main director up front, then the cast (the full director list is in the modal).
    let directors = Array(model.directorNames.prefix(1))
    let allActors = model.castNames
    let actors = Array(allActors.prefix(12))
    let hasMore = allActors.count > actors.count || model.directorNames.count > directors.count
    if !actors.isEmpty || !directors.isEmpty {
      MediaShelf(
        title: "Cast & Crew".localized,
        showsChevron: hasMore,
        onHeaderTap: hasMore ? { showCastCrew = true } : nil
      ) {
        ForEach(directors, id: \.self) { name in
          facetLink(model.directorRoute(name)) {
            CastAvatarView(
              imageURL: ActorImageProvider.photoURLString(for: name),
              name: name, role: "Director".localized)
          }
        }
        ForEach(actors, id: \.self) { name in
          facetLink(model.actorRoute(name)) {
            CastAvatarView(
              imageURL: ActorImageProvider.photoURLString(for: name),
              name: name, role: "Actor".localized)
          }
        }
      }
    }
  }

  /// For an actor show the character (`description`); for crew show the profession.
  private func staffRole(_ member: CastCrewMember) -> String? {
    let character = (member.role ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if !character.isEmpty { return character }
    return member.professionText
  }

  private func staffRoute(_ member: CastCrewMember) -> (any Hashable)? {
    member.professionKey == "DIRECTOR"
    ? model.directorRoute(member.displayName)
    : model.actorRoute(member.displayName)
  }

  @ViewBuilder
  private func facetLink<Label: View>(_ route: (any Hashable)?, @ViewBuilder label: () -> Label) -> some View {
    if let route {
      NavigationLink(value: route) {
        label()
      }
      .buttonStyle(.plain)
    } else {
      label()
    }
  }
}

// MARK: - Comments

/// Row that opens the comments sheet.
struct MediaCommentsSection: View {
  @Binding var showComments: Bool
  let isSkeleton: Bool

  @ViewBuilder
  var body: some View {
    if FeatureFlags.comments, !isSkeleton {
      Button {
        showComments = true
      } label: {
        HStack(spacing: 12) {
          Image(systemName: "bubble.left.and.bubble.right.fill")
            .font(.system(size: 18))
            .foregroundStyle(Color.accentColor)
          Text("Comments".localized)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color.KinoPub.text)
          Spacer()
          Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.KinoPub.subtitle)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.KinoPub.surface)
        )
        .padding(.horizontal, 20)
      }
      .buttonStyle(.plain)
    }
  }
}
