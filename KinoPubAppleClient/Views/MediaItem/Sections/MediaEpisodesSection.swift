//
//  MediaEpisodesSection.swift
//  KinoPubAppleClient
//
//  Season picker + horizontal episode shelf for series detail pages. Render-only: play routes,
//  watched toggles, and download menus come from `MediaItemModel` as display facets, so this view
//  never touches provider transport types.
//

import SwiftUI
import KinoPubDomain
import KinoPubUI

/// Season picker + episode cards for a series. Owns only the selected-season local state.
struct MediaEpisodesSection: View {
  @ObservedObject var model: MediaItemModel
  @EnvironmentObject private var libraryState: LibraryViewState
  @EnvironmentObject private var homeSettings: HomeBrowseSettings
  @Environment(\.openPlayer) private var openPlayer

  @ViewBuilder
  var body: some View {
    let seasons = model.episodesDisplay()
    if !seasons.isEmpty {
      let season = currentSeason(in: seasons)
      VStack(alignment: .leading, spacing: 12) {
        franchisePicker
        if model.franchiseSeasons.count <= 1 {
          seasonPicker(seasons: seasons, current: season)
        }
        ScrollViewReader { proxy in
          ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
              ForEach(model.episodeDisplays(in: season.number)) { episode in
                if let intent = episode.playIntent {
                  Button {
                    openPlayer(intent)
                  } label: {
                    episodeCard(episode)
                  }
                  .buttonStyle(.plain)
                  .id(episode.id)
                  .contextMenu {
                    Button {
                      episode.toggleWatched()
                    } label: {
                      let watched = episode.watched
                      Label(
                        watched ? "Mark as Unwatched".localized : "Mark as Watched".localized,
                        systemImage: watched ? "eye.fill" : "eye")
                    }
                    episode.downloadMenu()
                  } preview: {
                    // Custom preview: the default lift clips the card's rounded bottom corners (over the
                    // text). Render the card on its own padded platter so nothing is cut off.
                    episode.preview()
                  }
                }
              }
            }
            .padding(.horizontal, 20)
          }
          // Once the real item loads, jump to the last episode the user watched.
          .onChange(of: model.itemLoaded) { loaded in
            if loaded { scrollToResume(proxy: proxy, seasons: seasons) }
          }
          .onAppear {
            if model.itemLoaded { scrollToResume(proxy: proxy, seasons: seasons) }
          }
        }
      }
      .task(id: episodeRatingsTaskID) {
        model.setEpisodeRatingsVisible(homeSettings.showsEpisodeIMDbRatings)
      }
    }
  }

  /// One episode card: poster, metadata line, watched eye, and the download-status badge.
  private func episodeCard(_ episode: MediaEpisodeDisplay) -> some View {
    EpisodeCard(
      imageURL: episode.thumbnail,
      overline: episode.overline,
      title: episode.title,
      footnote: Swift.Duration.seconds(max(episode.duration, 60)).formatted(
        .units(allowed: [.minutes], width: .abbreviated)),
      progress: episode.progress,
      imdbRating: episode.imdbRating
    )
    .overlay(alignment: .topTrailing) {
      if episode.watched {
        // Neutral "watched" eye (not the loud accent checkmark).
        Image(systemName: "eye.fill")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(.white)
          .padding(6)
          .background(Circle().fill(.black.opacity(0.5)))
          .padding(8)
      }
    }
    .overlay(alignment: .bottomTrailing) {
      // Downloads are keyed on the series id (DownloadMeta.id == series id), not the
      // episode id — so the badge must query the series id to actually match.
      MediaDownloadBadge(
        libraryState: libraryState,
        itemId: episode.downloadItemId,
        video: episode.downloadVideo,
        season: episode.downloadSeason)
    }
  }

  private var episodeRatingsTaskID: String {
    "\(homeSettings.showsEpisodeIMDbRatings)-\(model.episodeRatingsTaskKey)"
  }

  /// Default to the season holding the last watched episode; fall back to the first season.
  private func currentSeason(in seasons: [MediaSeasonDisplay]) -> MediaSeasonDisplay {
    if let id = model.selectedFranchiseID,
       let match = seasons.first(where: { $0.number == id }) {
      return match
    }
    if let number = model.selectedSeasonNumber,
       let match = seasons.first(where: { $0.number == number }) {
      return match
    }
    if let number = model.resumeEpisode?.season,
       let match = seasons.first(where: { $0.number == number }) {
      return match
    }
    return seasons[0]
  }

  private func scrollToResume(proxy: ScrollViewProxy, seasons: [MediaSeasonDisplay]) {
    // Only auto-scroll while showing the auto-selected season (don't fight manual season changes).
    guard model.selectedSeasonNumber == nil,
          let resume = model.resumeEpisode,
          resume.season == currentSeason(in: seasons).number
    else { return }
    withAnimation {
      // Center the current episode horizontally so it's the focus when the series page opens.
      proxy.scrollTo(LegacyMediaIdentity.episodeID(for: resume.episodeID), anchor: .center)
    }
  }

  /// The provider's franchise chips (sibling seasons) above the episodes; selecting one switches
  /// the episode shelf in place (the details of each season are prefetched by the model).
  @ViewBuilder
  private var franchisePicker: some View {
    let entries = model.franchiseSeasons
    if entries.count > 1 {
      // The picker id is the season number; the current series' season is the default selection.
      let currentSeason = model.currentFranchiseSeason
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(entries, id: \.number) { entry in
            let selected = entry.number == (model.selectedFranchiseID ?? currentSeason)
            Button {
              withAnimation(.easeInOut(duration: 0.18)) {
                model.selectedFranchiseID = entry.number == currentSeason ? nil : entry.number
              }
            } label: {
              SeasonChip(title: "\(("Season".localized)) \(entry.number)", selected: selected)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
          }
        }
        .padding(.horizontal, 20)
      }
      .scrollIndicators(.hidden)
    }
  }

  @ViewBuilder
  private func seasonPicker(seasons: [MediaSeasonDisplay], current: MediaSeasonDisplay) -> some View {
    if seasons.count > 1 {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(seasons) { season in
            let selected = season.number == current.number
            Button {
              withAnimation(.easeInOut(duration: 0.18)) {
                model.selectedSeasonNumber = season.number
              }
            } label: {
              SeasonChip(title: season.title, selected: selected)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
          }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 2)
      }
    } else {
      Text(current.title)
        .font(.system(size: 20, weight: .bold))
        .foregroundStyle(Color.KinoPub.text)
        .padding(.horizontal, 20)
    }
  }
}

private struct SeasonChip: View {
  let title: String
  let selected: Bool
  @State private var hovering = false

  var body: some View {
    chip
      .scaleEffect(hovering ? 1.04 : 1)
      .onHover { hovering = $0 }
      .animation(.easeOut(duration: 0.14), value: hovering)
  }

  @ViewBuilder
  private var chip: some View {
    let label = Text(title)
      .font(.system(size: 15, weight: selected ? .semibold : .medium))
      .foregroundStyle(selected || hovering ? Color.KinoPub.text : Color.KinoPub.subtitle)
      .padding(.horizontal, 15)
      .frame(height: 34)
      .contentShape(Capsule())

    if selected {
      label.systemGlass(in: Capsule())
    } else {
      label.background(Capsule().fill(Color.white.opacity(hovering ? 0.1 : 0)))
    }
  }
}
