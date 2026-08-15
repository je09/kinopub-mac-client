//
//  PlayerSubtitleOverlay.swift
//  KinoPubAppleClient
//
//  The active external (Anime365 WebVTT) subtitle cue, centered above the bottom controls.
//

import SwiftUI

struct PlayerSubtitleOverlay: View {
  let cue: String?

  var body: some View {
    if let cue, !cue.isEmpty {
      Text(cue)
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.9), radius: 3, x: 0, y: 1)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.55).clipShape(RoundedRectangle(cornerRadius: 6)))
        .padding(.bottom, 12)
    }
  }
}

import KinoPubDomain

/// Labels an Anime365 rendition for the subtitle menu (language-bound subtitle tracks).
func subtitleTranslationTitle(_ option: ProviderTranslationOption) -> String {
  switch option.type {
  case "subRu": return "Русские субтитры"
  case "subEn": return "English subtitles"
  case "subOther": return "Субтитры (other)"
  default: return "Subtitles".localized + (option.typeLang.map { " (\($0))" } ?? "")
  }
}
