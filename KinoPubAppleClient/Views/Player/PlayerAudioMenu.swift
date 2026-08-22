//
//  PlayerAudioMenu.swift
//  KinoPubAppleClient
//
//  Audio track menu: the provider's dubbing choices (Anime365 translations) first, then any
//  in-stream audio tracks. Selecting a dubbing re-resolves the source with that translation.
//

import SwiftUI

struct PlayerAudioMenu: View {
  @ObservedObject var manager: PlayerManager

  var body: some View {
    if !manager.audioOptions.isEmpty || !manager.audioTranslationChoices.isEmpty {
      Menu {
        if !manager.audioTranslationChoices.isEmpty {
          ForEach(manager.audioTranslationChoices, id: \.id) { choice in
            Button {
              manager.selectTranslation(choice.id)
            } label: {
              if manager.selectedAudioTranslationID == choice.id {
                Label(choice.title, systemImage: "checkmark")
              } else {
                Text(choice.title)
              }
            }
          }
          if !manager.audioOptions.isEmpty { Divider() }
        }
        ForEach(manager.audioOptions) { option in
          Button {
            manager.selectAudio(option.id)
          } label: {
            if option.id == manager.selectedAudioID {
              Label(option.title, systemImage: "checkmark")
            } else {
              Text(option.title)
            }
          }
        }
      } label: {
        PlayerAuxiliaryControlLabel(systemImage: "waveform", showsChevron: true)
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .playerAuxiliaryHover(width: 42)
      .help("Audio".localized)
    }
  }
}
