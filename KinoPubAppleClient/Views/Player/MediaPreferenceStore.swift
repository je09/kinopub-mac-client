import AVFoundation
import Foundation
import KinoPubDomain

@MainActor
final class MediaPreferenceStore {
  private let preferences: any UserPreferences
  private let libraryState: LibraryViewState

  init(preferences: any UserPreferences, libraryState: LibraryViewState) {
    self.preferences = preferences
    self.libraryState = libraryState
  }

  var streamQuality: StreamQuality { preferences.streamQuality }
  var threeDMode: ThreeDMode { preferences.threeDMode }

  func setStreamQuality(_ quality: StreamQuality) {
    preferences.setStreamQuality(quality)
  }

  func setThreeDMode(_ mode: ThreeDMode) {
    preferences.setThreeDMode(mode)
  }

  func applyPreferredAudio(to item: AVPlayerItem, itemID: ContentID?) async {
    guard let itemID,
          let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return }
    let options = group.options
    let preference = libraryState.audioPreference(itemId: itemID)
    let selected: AVMediaSelectionOption?
    if let preference {
      selected = options.first { $0.displayName == preference.displayName }
        ?? options.first { $0.extendedLanguageTag == preference.languageTag }
        ?? (options.indices.contains(preference.index) ? options[preference.index] : nil)
    } else {
      selected = options.first(where: isOriginalAudioOption) ?? group.defaultOption
    }
    if let selected { item.select(selected, in: group) }
  }

  func restorePreferredSubtitle(
    to item: AVPlayerItem,
    itemID: ContentID?
  ) async -> Task<Void, Never>? {
    guard let itemID,
          let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return nil }
    let preference = libraryState.subtitlePreference(itemId: itemID)
    let selected: AVMediaSelectionOption?
    if let preference, preference.isEnabled {
      selected = group.options.first { $0.displayName == preference.displayName }
        ?? group.options.first { $0.extendedLanguageTag == preference.languageTag }
        ?? preference.index.flatMap { group.options.indices.contains($0) ? group.options[$0] : nil }
        ?? group.defaultOption
    } else if preference != nil {
      selected = nil
    } else {
      selected = group.defaultOption
    }
    item.select(selected, in: group)
    return Task { [weak item] in
      try? await Task.sleep(for: .milliseconds(250))
      guard !Task.isCancelled, let item else { return }
      item.select(selected, in: group)
    }
  }

  func captureSelection(from item: AVPlayerItem, itemID: ContentID?) async {
    guard let itemID else { return }
    await captureAudio(from: item, itemID: itemID)
    await captureSubtitle(from: item, itemID: itemID)
  }

  private func captureAudio(from item: AVPlayerItem, itemID: ContentID) async {
    guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible),
          let selected = item.currentMediaSelection.selectedMediaOption(in: group),
          let index = group.options.firstIndex(of: selected)
    else { return }
    await libraryState.setAudioPreference(
      itemId: itemID,
      .init(
        displayName: selected.displayName,
        languageTag: selected.extendedLanguageTag,
        index: index))
  }

  private func captureSubtitle(from item: AVPlayerItem, itemID: ContentID) async {
    guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
    let selected = item.currentMediaSelection.selectedMediaOption(in: group)
    let preference: LibraryRepository.SubtitlePreference
    if let selected {
      preference = .init(
        isEnabled: true,
        displayName: selected.displayName,
        languageTag: selected.extendedLanguageTag,
        index: group.options.firstIndex(of: selected))
    } else {
      preference = .init(isEnabled: false, displayName: nil, languageTag: nil, index: nil)
    }
    await libraryState.setSubtitlePreference(itemId: itemID, preference)
  }

  private func isOriginalAudioOption(_ option: AVMediaSelectionOption) -> Bool {
    let name = option.displayName
      .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
      .lowercased()
    return name.contains("original") || name.contains("оригинал")
  }
}
