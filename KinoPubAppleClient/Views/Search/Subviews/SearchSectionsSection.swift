//
//  SearchSectionsSection.swift
//  KinoPubAppleClient
//
//  Compact Apple TV-style live search results.
//

import SwiftUI
import KinoPubDomain
import KinoPubUI

struct SearchSectionsSection: View {
  @ObservedObject var model: SearchModel
  @EnvironmentObject private var navigationState: NavigationState
  let onBookmark: (MediaSummary) -> Void
  @State private var hoveredItemID: Int?

  var body: some View {
    Group {
      if model.searching && model.allResults.isEmpty {
        loadingState
      } else if model.allResults.isEmpty && model.people.isEmpty {
        emptyState
      } else {
        results
      }
    }
    .accessibilityIdentifier(AccessibilityID.searchCommittedResults)
  }

  private var results: some View {
    VStack(alignment: .leading, spacing: 20) {
      if !model.allResults.isEmpty {
        LazyVStack(spacing: 6) {
          ForEach(model.allResults, id: \.id) { item in
            resultRow(item)
          }
        }
      }

      if !model.people.isEmpty { castCrewSection }

      if !model.failedScopes.isEmpty {
        Text("Some results couldn't be loaded".localized)
          .accessibilityIdentifier(AccessibilityID.searchPartialFailure)
          .font(.system(size: 12))
          .foregroundStyle(Color.KinoPub.subtitle)
          .frame(maxWidth: .infinity, alignment: .center)
          .padding(.vertical, 12)
      }
    }
    .padding(.horizontal, 6)
    .padding(.top, 20)
    .padding(.bottom, 24)
  }

  private func resultRow(_ item: MediaSummary) -> some View {
    NavigationLink(value: Route.detailsByID(item.id)) {
      HStack(spacing: 14) {
        CachedAsyncImage(url: URL(string: item.posters.medium)) { image in
          image
            .resizable()
            .renderingMode(.original)
            .aspectRatio(contentMode: .fill)
        } placeholder: {
          Color.KinoPub.skeleton
        }
        .frame(width: 48, height: 72)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

        VStack(alignment: .leading, spacing: 3) {
          Text(item.localizedTitle)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color.KinoPub.text)
            .lineLimit(1)

          Text(item.searchMetaLine)
            .font(.system(size: 15))
            .foregroundStyle(Color.KinoPub.subtitle)
            .lineLimit(1)
        }

        Spacer(minLength: 0)
      }
      .padding(.horizontal, 12)
      .frame(maxWidth: .infinity, minHeight: 94, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(
            hoveredItemID == item.id
              ? Color.KinoPub.selectionBackground.opacity(1.35)
              : Color.KinoPub.selectionBackground))
      .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
    }
    .simultaneousGesture(TapGesture().onEnded { model.recordRecent(item) })
    .contextMenu {
      Button {
        model.recordRecent(item)
        navigationState.searchRoutes.append(.detailsByID(item.id))
      } label: {
        Label("Open".localized, systemImage: "info.circle")
      }
      Button {
        onBookmark(item)
      } label: {
        Label("Add to bookmarks".localized, systemImage: "bookmark")
      }
    }
    .accessibilityLabel("\(item.localizedTitle), \(item.searchMetaLine)")
  }

  private var castCrewSection: some View {
    MediaShelf(
      title: "Cast & Crew".localized,
      horizontalPadding: 0,
      onHeaderTap: {
        navigationState.searchRoutes.append(.castCrew(model.people, "Cast & Crew".localized))
      }
    ) {
      ForEach(model.people) { person in
        NavigationLink(value: Route.personSearch(person.name, person.field.rawValue, person.displayName)) {
          CastAvatarView(
            imageURL: ActorImageProvider.photoURLString(for: person.name),
            name: person.displayName,
            role: person.roleLabel)
        }
        .buttonStyle(.plain)
      }
    }
  }

  private var loadingState: some View {
    VStack(spacing: 14) {
      ProgressView()
      Text("Searching…".localized)
        .foregroundStyle(Color.KinoPub.subtitle)
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 80)
  }

  private var emptyState: some View {
    EmptyStateView(
      systemImage: "magnifyingglass",
      title: "Nothing found".localized,
      message: "Try a different title, actor or director.".localized)
      .padding(.top, 80)
  }
}
