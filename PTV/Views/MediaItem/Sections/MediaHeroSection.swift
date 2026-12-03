//
//  MediaHeroSection.swift
//  PTV
//
//  Hero block of the media detail page: backdrop, title, plot, badges, ratings, vote pills and the
//  primary/secondary action buttons. Render-only: all behavior goes through `MediaItemModel`.
//

import SwiftUI
import PTVDomain
import PTVUI

#if os(iOS)
private struct MobileMediaHeroLayout<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    content()
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.bottom, 24)
  }
}
#endif

/// Hero + action row. The download menu's content lives in `MediaDownloadMenu`.
struct MediaHeroSection: View {
  @ObservedObject var model: MediaItemModel
  @EnvironmentObject private var libraryState: LibraryViewState
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.openPlayer) private var openPlayer
#if os(iOS)
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
  @Binding var plotExpanded: Bool
  @Binding var showCastCrew: Bool
  @Binding var showCreateFolder: Bool
  @Binding var newFolderName: String
  let usesSidebar: Bool
  var videoMuted: Binding<Bool> = .constant(true)

  private var isSkeleton: Bool { !model.itemLoaded }
  private var heroDisplay: MediaHeroDisplay { model.heroDisplay }

  private var heroHeight: CGFloat {
#if os(iOS)
    dynamicTypeSize.isAccessibilitySize ? 720 : 558
#else
    558
#endif
  }

  var body: some View {
    HeroBackdrop(
      imageURL: heroDisplay.posterURL,
      videoURL: heroDisplay.trailerURL,
      height: heroHeight,
      leadingScrim: true,
      bottomScrim: false,
      style: .splitView,
      videoMuted: videoMuted,
      showsCarouselControls: false
    ) {
#if os(iOS)
      if horizontalSizeClass == .compact {
        MobileMediaHeroLayout { mobileHeroMainColumn }
      } else {
        regularHeroLayout
      }
#else
      regularHeroLayout
#endif
    }
#if os(iOS)
    .overlay(alignment: .topTrailing) {
      HStack(spacing: 12) {
        secondaryActions
      }
      .padding(.top, 48)
      .padding(.trailing, 16)
    }
#endif
  }

  private var regularHeroLayout: some View {
    HStack(alignment: .bottom, spacing: 24) {
      regularHeroMainColumn
        .frame(maxWidth: AppleTVLayout.heroContentWidth, alignment: .leading)
      Spacer(minLength: 0)
      castSummary
        .frame(width: 213, alignment: .leading)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.bottom, 39)
  }

  private var mobileHeroMainColumn: some View {
    VStack(alignment: .leading, spacing: 8) {
      heroIdentity
      mobileHeroMetadata
      playButton
    }
  }

  private var regularHeroMainColumn: some View {
    VStack(alignment: .leading, spacing: 8) {
      heroIdentity
      heroPlot
      regularHeroMetadata
      platformHeroActions
    }
  }

  @ViewBuilder
  private var platformHeroActions: some View {
#if os(iOS)
    playButton
#else
    heroActions
#endif
  }

  private var heroIdentity: some View {
    Group {
      Text(heroDisplay.localizedTitle)
        .font(.largeTitle.bold())
        .foregroundStyle(.white)
        .skeleton(enabled: isSkeleton, size: CGSize(width: 240, height: 36))

      Text(genreLine)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .lineLimit(1)
        .skeleton(enabled: isSkeleton, size: CGSize(width: 180, height: 16))
    }
  }

  @ViewBuilder
  private var heroPlot: some View {
    if !heroDisplay.plot.isEmpty {
      HStack(alignment: .bottom, spacing: 8) {
        Text(heroDisplay.plot)
          .font(.subheadline)
          .foregroundStyle(.white.opacity(0.95))
          .lineLimit(plotExpanded ? nil : 2)
          .multilineTextAlignment(.leading)
        Button(plotExpanded ? "Show less".localized : "Show more".localized) {
          withAnimation(reduceMotion ? nil : .default) { plotExpanded.toggle() }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.white.opacity(0.82))
        .buttonStyle(.plain)
        .frame(minHeight: 44)
        .fixedSize()
      }
    }
  }

  private var mobileHeroMetadata: some View {
    VStack(alignment: .leading, spacing: 6) {
      MetadataRow(items: heroBadges, textColor: .white.opacity(0.82))
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 10) {
          ContentItemRatingView(
            imdbScore: heroDisplay.imdbRating,
            kinopoiskScore: heroDisplay.kinopoiskRating,
            kinopubScore: heroDisplay.kinopubRating,
            malScore: heroDisplay.malRating,
            showsBackground: false)
          voteControl
        }
      }
    }
  }

  private var regularHeroMetadata: some View {
    HStack(spacing: 10) {
      MetadataRow(items: heroBadges, textColor: .white.opacity(0.82))
      ContentItemRatingView(
        imdbScore: heroDisplay.imdbRating,
        kinopoiskScore: heroDisplay.kinopoiskRating,
        kinopubScore: heroDisplay.kinopubRating,
        malScore: heroDisplay.malRating,
        showsBackground: false)
      voteControl
    }
    .fixedSize(horizontal: true, vertical: false)
  }

  @ViewBuilder
  private var castSummary: some View {
    let actors = model.castNames.prefix(3).joined(separator: ", ")
    let director = model.directorNames.first
    if !actors.isEmpty || director != nil {
      Button {
        showCastCrew = true
      } label: {
        VStack(alignment: .leading, spacing: 4) {
          if !actors.isEmpty {
            Text("\("Starring".localized) \(actors)")
              .lineLimit(2)
          }
          if let director {
            Text("\("Director".localized) \(director)")
              .lineLimit(1)
          }
        }
        .font(.system(size: 13))
        .foregroundStyle(.white.opacity(0.82))
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Cast & Crew".localized)
    }
  }

  private var genreLine: String {
    heroDisplay.genreLine
  }

  private var heroBadges: [MetadataRow.Item] {
    var items: [MetadataRow.Item] = []
    if let year = heroDisplay.year, year > 0 {
      items.append(.init(text: "\(year)", isBadge: false))
    }
    // Year + country in the hero for both movies and series.
    if let country = heroDisplay.country, !country.isEmpty {
      items.append(.init(text: country, isBadge: false))
    }
    // Movies also show their runtime in the hero; for series the durations live in the info block.
    if !heroDisplay.isSeries, !heroDisplay.movieDurationText.isEmpty {
      items.append(.init(text: heroDisplay.movieDurationText, isBadge: false))
    }
    if let quality = heroDisplay.qualityBadge {
      items.append(.init(text: quality, isBadge: true))
    }
    if heroDisplay.hasAC3 {
      items.append(.init(text: "AC3", isBadge: true))
    }
    return items
  }

  // MARK: - Hero actions

  @ViewBuilder
  private var heroActions: some View {
    if usesSidebar {
      // Wide Mac window: everything on one row.
      HStack(spacing: 12) {
        playButton
        secondaryActions
      }
    } else {
      // Narrow Mac window: the play button gets a full-width row; circle actions sit below.
      VStack(spacing: 14) {
        playButton
        HStack(spacing: 12) {
          secondaryActions
          Spacer(minLength: 0)
        }
      }
    }
  }

  @ViewBuilder
  private var secondaryActions: some View {
    // Watchlist ("Буду смотреть") is a serials-only feature on kino.pub; Anime365 titles opt in
    // for every kind. Movies use the whole-item "watched" mark (per-episode for series).
    if model.showsWatchlistButton {
      watchlistButton
    } else {
      watchedButton
    }
    bookmarkMenu
    if model.canDownload {
      downloadButton
    }
    // Trailer button removed from the hero — the Trailers shelf below already exposes it.
    // Like/dislike moved next to the ratings (see `voteControl`).
  }

  private var watchlistButton: some View {
    // Optimistic local state first, server flag as the fallback. The lookup is provider-qualified:
    // a kino.pub and an Anime365 title sharing a numeric id must never read each other's state.
    let inWatchlist = libraryState.inWatchlist(itemId: model.contentID)
      ?? (heroDisplay.inWatchlist == true)
    return circleIconButton(
      inWatchlist ? "checkmark" : "plus",
      accessibility: inWatchlist ? "Remove from Watchlist" : "Add to Watchlist"
    ) {
      model.toggleWatchlist()
    }
  }

  /// Like / dislike pills with their counts, shown next to the ratings. kino.pub voting is one-time.
  private var voteControl: some View {
    HStack(spacing: 8) {
      voteButton(up: true)
      voteButton(up: false)
    }
  }

  private func voteButton(up: Bool) -> some View {
    let active = model.myVote == (up ? .up : .down)
    let count = up ? model.likeCount : model.dislikeCount
    let filled = up ? "hand.thumbsup.fill" : "hand.thumbsdown.fill"
    let outline = up ? "hand.thumbsup" : "hand.thumbsdown"
    // Active like uses the kino.pub chip colour so it reads as part of the rating; dislike turns red.
    let activeColor: Color = up ? RatingBrand.kinopubTeal : Color(red: 0.88, green: 0.36, blue: 0.36)
    let activeForeground: Color = up ? .black : .white
    return Button {
      model.vote(up: up)
    } label: {
      HStack(spacing: 5) {
        Image(systemName: active ? filled : outline)
          .font(.system(size: 13, weight: .semibold))
        if count > 0 {
          Text(count.formatted(.number))
            .font(.system(size: 13, weight: .semibold))
        }
      }
      .foregroundStyle(active ? activeForeground : Color.PTV.text)
      .padding(.horizontal, 11)
      .padding(.vertical, 6)
      .background(
        Capsule(style: .continuous)
          .fill(active ? activeColor : Color.PTV.selectionBackground))
      .frame(minHeight: 44)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(up ? "Like" : "Dislike")
  }

  private var watchedButton: some View {
    let watched = model.isMovieWatched
    return circleIconButton(
      watched ? "eye.fill" : "eye",
      accessibility: watched ? "Mark as Unwatched" : "Mark as Watched"
    ) {
      model.toggleWatched()
    }
  }

  @ViewBuilder
  private var bookmarkMenu: some View {
    Menu {
      ForEach(libraryState.bookmarkFolders) { folder in
        let isOn = libraryState.bookmarkFolderID(for: folder.id)
          .map { libraryState.isBookmarked(itemId: model.contentID, folderId: $0) } ?? false
        Button {
          model.toggleBookmark(folderId: folder.id, folderTitle: folder.title)
        } label: {
          // A checkmark marks folders this item is already in (was previously write-only/blind).
          if isOn {
            Label(folder.title, systemImage: "checkmark")
          } else {
            Text(folder.title)
          }
        }
      }
      Divider()
      Button {
        newFolderName = ""
        showCreateFolder = true
      } label: {
        Label("New folder…".localized, systemImage: "folder.badge.plus")
      }
    } label: {
      // Fill the icon when the item is in at least one folder.
      circleIcon(libraryState.isInAnyBookmarkFolder(itemId: model.mediaItemId) ? "folder.fill" : "folder")
    }
    .menuIndicator(.hidden)
    // `.button` + `.plain` renders our circle label faithfully (borderlessButton strips the
    // background and tints the symbol with the accent colour).
    .menuStyle(.button)
    .buttonStyle(.plain)
    .fixedSize()
    .accessibilityLabel("Add to Bookmark")
    .accessibilityIdentifier(AccessibilityID.bookmarkPicker)
  }

  private var downloadButton: some View {
    Menu {
      model.heroDownloadMenu()
    } label: {
      circleIcon(movieDownloadGlyph)
    }
    .menuIndicator(.hidden)
    .menuStyle(.button)
    .buttonStyle(.plain)
    .fixedSize()
    .accessibilityLabel("Download")
  }

  // MARK: - Play / Continue

  @ViewBuilder
  private var playButton: some View {
    let title = (model.heroHasResume ? "Continue" : (heroDisplay.isSeries ? "Watch" : "Play")).localized
    // On a narrow screen the play button spans the full width on its own row.
    let fullWidth = !usesSidebar
    if let intent = model.heroPlayIntent {
      Button {
        openPlayer(intent)
      } label: {
        playLabel(title, subtitle: model.heroResumeSubtitle, fullWidth: fullWidth)
      }
      .buttonStyle(.plain)
    }
  }

  private func playLabel(_ title: String, subtitle: String? = nil, fullWidth: Bool = false) -> some View {
    HeroPlayLabel(title: title, subtitle: subtitle, fullWidth: fullWidth)
  }

  private func circleIcon(_ systemName: String) -> some View {
    Image(systemName: systemName)
      .font(.system(size: 18, weight: .semibold))
      .foregroundStyle(.white)
      .frame(
        width: AppleTVLayout.heroButtonHeight,
        height: AppleTVLayout.heroButtonHeight)
      .background(Circle().fill(Color.white.opacity(0.18)))
  }

  /// Download icon glyph for a movie's download button, reflecting the client library state.
  private var movieDownloadGlyph: String {
    guard !heroDisplay.isSeries else { return "arrow.down.to.line" }
    switch libraryState.downloadStatus(itemId: model.mediaItemId, video: heroDisplay.firstVideoNumber, season: nil) {
    case .downloaded: return "arrow.down.circle.fill"
    case .downloading: return "arrow.down.circle"
    case .none: return "arrow.down.to.line"
    }
  }

  private func circleIconButton(
    _ systemName: String,
    accessibility: String,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      circleIcon(systemName)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(accessibility)
  }

}

private struct HeroPlayLabel: View {
  let title: String
  let subtitle: String?
  let fullWidth: Bool
  @State private var hovering = false

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "play.fill")
        .font(.system(size: 15, weight: .bold))
      VStack(alignment: .leading, spacing: 1) {
        Text(title)
          .font(.system(size: 16, weight: .semibold))
        if let subtitle {
          Text(subtitle)
            .font(.system(size: 11, weight: .semibold))
            .opacity(0.72)
        }
      }
    }
    .foregroundStyle(.black.opacity(0.92))
    .padding(.horizontal, 20)
    .frame(maxWidth: fullWidth ? .infinity : nil)
    .frame(minHeight: AppleTVLayout.heroButtonHeight)
    .background(Capsule().fill(.white.opacity(hovering ? 1 : 0.92)))
    .contentShape(Capsule())
    .scaleEffect(hovering ? 1.035 : 1)
    .shadow(color: .white.opacity(hovering ? 0.18 : 0), radius: 9)
    .onHover { hovering = $0 }
    .animation(.easeOut(duration: 0.14), value: hovering)
  }
}
