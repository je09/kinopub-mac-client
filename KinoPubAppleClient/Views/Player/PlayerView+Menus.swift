//
//  PlayerView+Menus.swift
//  KinoPubAppleClient
//
//  Subtitle and video-quality pickers for the player window — separate views so the screen stays
//  under the size limit. Render-only: the player manager owns all state.
//

import SwiftUI
import KinoPubKit
import KinoPubDomain

/// Video-quality picker (the player offers per-quality renditions).
struct PlayerQualityMenu: View {
  @ObservedObject var manager: PlayerManager

  var body: some View {
    Menu {
      ForEach(StreamQuality.allCases) { quality in
        Button {
          manager.setStreamQuality(quality)
        } label: {
          if quality == manager.streamQuality {
            Label(quality.title, systemImage: "checkmark")
          } else {
            Text(quality.title)
          }
        }
      }
    } label: {
      PlayerAuxiliaryControlLabel(systemImage: "waveform.circle", showsChevron: true)
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .playerAuxiliaryHover(width: 42)
    .help("Video Quality".localized)
  }
}

/// Subtitle picker: Off, provider subtitled renditions, then the external subtitle files.
struct PlayerSubtitleMenu: View {
  @ObservedObject var manager: PlayerManager

  var body: some View {
    Menu {
      Button {
        manager.selectSubtitle(nil)
        manager.setExternalSubtitlesEnabled(false)
      } label: {
        if manager.selectedSubtitleID == nil && !manager.externalSubtitlesEnabled {
          Label("Off".localized, systemImage: "checkmark")
        } else {
          Text("Off".localized)
        }
      }
      Divider()
      // Provider subtitled renditions (Anime365): one entry per translation language.
      ForEach(manager.translationOptions.filter { $0.kind == .subtitles }) { option in
        Button {
          manager.selectTranslation(option.id)
        } label: {
          if manager.selectedTranslationID == option.id {
            Label(subtitleTranslationTitle(option), systemImage: "checkmark")
          } else {
            Text(subtitleTranslationTitle(option))
          }
        }
      }
      ForEach(manager.subtitleOptions) { option in
        Button {
          manager.selectSubtitle(option.id)
          manager.setExternalSubtitlesEnabled(false)
        } label: {
          if option.id == manager.selectedSubtitleID {
            Label(option.title, systemImage: "checkmark")
          } else {
            Text(option.title)
          }
        }
      }
    } label: {
      PlayerAuxiliaryControlLabel(systemImage: "captions.bubble", showsChevron: true)
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .playerAuxiliaryHover(width: 42)
    .help("Subtitles".localized)
  }
}
