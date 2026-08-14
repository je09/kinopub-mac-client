//
//  MediaDescriptionSection.swift
//  KinoPubAppleClient
//
//  Plot + tappable genre chips. Renders a DTO-free `MediaDescriptionDisplay`; facet dispatch and
//  provider knowledge stay in the model.
//

import SwiftUI
import KinoPubUI

struct MediaDescriptionSection: View {
  let display: MediaDescriptionDisplay

  var body: some View {
    if !display.plot.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Text("Description")
          .font(.system(size: 22, weight: .bold))
          .foregroundStyle(Color.KinoPub.text)
        genreChips
        Text(display.plot)
          .font(.system(size: 14))
          .foregroundStyle(Color.KinoPub.text)
          .multilineTextAlignment(.leading)
      }
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .fill(Color.KinoPub.surface)
      )
      .padding(.horizontal, 20)
    }
  }

  /// Tappable genre chips. Each opens a catalog filtered by that genre, scoped
  /// to this item's own content type (a serial's genre opens serials, etc.).
  @ViewBuilder
  private var genreChips: some View {
    if !display.genres.isEmpty {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(display.genres) { genre in
            facetControl(route: genre.route, action: genre.action) {
              chip(genre.title.uppercased())
            }
          }
        }
      }
    }
  }

  private func chip(_ text: String) -> some View {
    Text(text)
      .font(.system(size: 12, weight: .semibold))
      .foregroundStyle(Color.accentColor)
      .padding(.horizontal, 10)
      .padding(.vertical, 5)
      .background(
        Capsule().fill(Color.accentColor.opacity(0.15))
      )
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
}
