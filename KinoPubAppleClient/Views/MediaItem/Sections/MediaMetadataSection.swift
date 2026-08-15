//
//  MediaMetadataSection.swift
//  KinoPubAppleClient
//
//  Apple TV-style "Information" + "Languages" block for the media detail page. Prefers a two-column
//  layout and falls back to a stacked one when too narrow. Preserves the IMDB / Kinopoisk deep
//  links (issue #44). Renders a DTO-free `MediaMetadataDisplay`; provider/DTO knowledge stays in
//  the model.
//

import SwiftUI
import KinoPubUI

struct MediaMetadataSection: View {

  let display: MediaMetadataDisplay

  var body: some View {
    // Prefer a two-column layout, but fall back to a stacked layout when the
    // available width is too narrow to fit both columns comfortably.
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .top, spacing: 48) {
        information
        languages
        Spacer(minLength: 0)
      }
      VStack(alignment: .leading, spacing: 24) {
        information
        languages
      }
    }
    .padding(.horizontal, 20)
  }

  // MARK: - Information

  private var information: some View {
    VStack(alignment: .leading, spacing: 12) {
      sectionTitle("Information".localized)

      if let yearFacet = display.yearFacet {
        facetRow(
          label: "Premiere".localized,
          value: "\(display.year ?? 0)",
          route: yearFacet.route,
          action: yearFacet.action)
      }

      if !display.countries.isEmpty {
        VStack(alignment: .leading, spacing: 2) {
          Text("Country".localized.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.KinoPub.subtitle)
          FlowLayout(spacing: 10, lineSpacing: 6) {
            ForEach(display.countries) { country in
              facetControl(route: country.route, action: country.action) {
                facetValueText(country.title, isLink: true)
              }
            }
          }
        }
      }

      if !display.directors.isEmpty {
        VStack(alignment: .leading, spacing: 2) {
          Text("Director".localized.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.KinoPub.subtitle)
          FlowLayout(spacing: 10, lineSpacing: 6) {
            ForEach(display.directors) { director in
              facetControl(route: director.route, action: director.action) {
                facetValueText(director.title, isLink: true)
              }
            }
          }
        }
      }

      let ratings = display.ratings
      if (ratings.imdbScore ?? 0) > 0 || (ratings.kinopoiskScore ?? 0) > 0
        || (ratings.kinopubScore ?? 0) > 0 || (ratings.malScore ?? 0) > 0 {
        VStack(alignment: .leading, spacing: 4) {
          Text("Rating".localized.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.KinoPub.subtitle)
          RatingsDetailRow(
            kinopubScore: ratings.kinopubScore,
            kinopubVotes: ratings.kinopubVotes,
            imdbScore: ratings.imdbScore,
            imdbVotes: ratings.imdbVotes,
            kinopoiskScore: ratings.kinopoiskScore,
            kinopoiskVotes: ratings.kinopoiskVotes,
            malScore: ratings.malScore)
        }
      }

      if display.isSeries {
        if let status = display.status {
          infoRow(label: "Status".localized, value: status)
        }
        if let total = display.totalText {
          infoRow(label: "Total".localized, value: total)
        }
        infoRow(label: "Duration".localized, value: display.durationText)
      }
    }
  }

  // MARK: - Languages

  @ViewBuilder
  private var languages: some View {
    if let voice = display.voice, !voice.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        sectionTitle("Languages".localized)
        infoRow(label: "Audio", value: voice)
      }
    }
  }

  // MARK: - Building blocks

  private func sectionTitle(_ text: String) -> some View {
    Text(text)
      .font(.system(size: 22, weight: .bold))
      .foregroundStyle(Color.KinoPub.text)
  }

  private func infoRow(label: String, value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label.uppercased())
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Color.KinoPub.subtitle)
      Text(value)
        .font(.system(size: 14))
        .foregroundStyle(Color.KinoPub.text)
    }
  }

  /// A tappable facet row whose value opens a filtered catalog / deep link.
  @ViewBuilder
  private func facetRow(
    label: String,
    value: String,
    route: (any Hashable)?,
    action: (() -> Void)?
  ) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(label.uppercased())
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Color.KinoPub.subtitle)
      facetControl(route: route, action: action) {
        facetValueText(value, isLink: route != nil || action != nil)
      }
    }
  }

  @ViewBuilder
  private func facetControl<Label: View>(
    route: (any Hashable)?,
    action: (() -> Void)?,
    @ViewBuilder label: () -> Label
  ) -> some View {
    if let action {
      Button(action: action) {
        label()
      }
      .buttonStyle(.plain)
    } else if let route {
      NavigationLink(value: route) {
        label()
      }
      .buttonStyle(.plain)
    } else {
      label()
    }
  }

  private func facetValueText(_ value: String, isLink: Bool) -> some View {
    Text(value)
      .font(.system(size: 14, weight: isLink ? .semibold : .regular))
      .foregroundStyle(isLink ? Color.accentColor : Color.KinoPub.text)
  }
}
