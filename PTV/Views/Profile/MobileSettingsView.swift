import SwiftUI
import PTVKit
import PTVUI

#if os(iOS)
struct MobileSettingsView: View {
  @EnvironmentObject private var appearance: AppearanceSettings
  @EnvironmentObject private var homeSettings: HomeBrowseSettings
  @Environment(\.featureFactories) private var injectedFeatures
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @StateObject private var model: PreferencesSettingsModel
  @State private var cacheBytes = 0
  @State private var showStorage = false

  private let imageCache: ImageCacheActions
  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }

  init(
    imageCache: ImageCacheActions,
    model: @autoclosure @escaping () -> PreferencesSettingsModel
  ) {
    self.imageCache = imageCache
    _model = StateObject(wrappedValue: model())
  }

  @ViewBuilder
  var body: some View {
    if ProcessInfo.processInfo.environment["PTV_LAYOUT_SETTINGS_PANE"] == "sources" {
      ProviderSettingsView(
        preferences: features.providerPreferenceStore,
        accounts: features.providerAccounts,
        animeConfig: features.animeConfig)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    } else {
      settingsForm
    }
  }

  private var settingsForm: some View {
    Form {
      Section("Appearance".localized) {
        accentSwatches
      }

      Section("Playback".localized) {
        Picker("Maximum Quality".localized, selection: Binding(
          get: { model.streamQuality },
          set: { model.changeStreamQuality(to: $0) }
        )) {
          ForEach(StreamQuality.allCases) { Text($0.title).tag($0) }
        }

        Picker("Select Language".localized, selection: $model.selectedLanguage) {
          ForEach(model.availableLanguages.keys.sorted(), id: \.self) { key in
            Text(model.availableLanguages[key, default: key]).tag(key)
          }
        }
        .onChange(of: model.selectedLanguage) { model.changeLanguage(to: $0) }
      }

      Section("Content".localized) {
        Picker("Home rating source", selection: $homeSettings.ratingSource) {
          ForEach(HomeRatingSource.allCases) { source in
            Text(source.title).tag(source)
          }
        }
        Toggle("Show IMDb ratings on episodes", isOn: $homeSettings.showsEpisodeIMDbRatings)
      }

      Section("Device".localized) {
        NavigationLink("Device settings".localized) {
          DeviceSettingsView(model: features.profile.makeDeviceSettingsModel())
        }
      }

      Section("Storage".localized) {
        Button("Storage".localized) { showStorage = true }
        LabeledContent(
          "Image cache".localized,
          value: Int64(cacheBytes).formatted(.byteCount(style: .file)))
        Button("Clear image cache".localized, role: .destructive) {
          imageCache.clear()
          refreshCacheUsage()
        }
        .disabled(cacheBytes == 0)
      }

      Section {
        Toggle(
          "Enable experimental features".localized,
          isOn: Binding(
            get: { model.experimentalFeaturesEnabled },
            set: { model.setExperimentalFeaturesEnabled($0) }))

        if model.experimentalFeaturesEnabled {
          NavigationLink("Sources".localized) {
            ProviderSettingsView(
              preferences: features.providerPreferenceStore,
              accounts: features.providerAccounts,
              animeConfig: features.animeConfig)
          }
        }
      } header: {
        Text("Experimental".localized)
      } footer: {
        Text("Show experimental features. Note that they may be unfinished or buggy.".localized)
      }

      Section {
        NavigationLink("About".localized) {
          MobileAboutSettingsView(accent: appearance.accent)
        }
      }
    }
    .navigationTitle("Settings".localized)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.hidden, for: .tabBar)
    .onAppear { refreshCacheUsage() }
    .sheet(isPresented: $showStorage) {
      StorageBreakdownView(store: features.downloads.makeStorageStore())
    }
    .alert(isPresented: $model.shouldShowRestartAlert) {
      Alert(
        title: Text("Restarting the app"),
        message: Text("The app will restart to apply the language change."),
        primaryButton: .default(Text("OK")) { model.restartApplication() },
        secondaryButton: .cancel())
    }
  }

  private var accentSwatches: some View {
    HStack(spacing: 14) {
      ForEach(AppAccent.allCases) { accent in
        Button {
          withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) {
            appearance.accent = accent
          }
        } label: {
          ZStack {
            Circle().fill(accent.color).frame(width: 25, height: 25)
            if appearance.accent == accent {
              Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(accent.foregroundColor)
            }
          }
          .padding(3)
          .overlay {
            Circle().stroke(appearance.accent == accent ? Color.primary : .clear, lineWidth: 2)
          }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accent.title.localized)
        .accessibilityAddTraits(appearance.accent == accent ? .isSelected : [])
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func refreshCacheUsage() {
    cacheBytes = imageCache.diskUsageBytes()
  }
}

private struct MobileAboutSettingsView: View {
  let accent: AppAccent

  var body: some View {
    Form {
      Section {
        LabeledContent("App version".localized, value: appVersionDescription)
      }

      Section {
        creditRow("Original author".localized, name: "Kirill Kunst", url: "https://github.com/leoru/kinopub-apple-client")
        creditRow("Major contributor".localized, name: "Dungeon Master", url: "https://github.com/dungeon-master-xx/kinopub-apple-client")
        creditRow("Maintainer".localized, name: "je09", url: "https://github.com/je09/kinopub-mac-client")
      } header: {
        Text("Credits".localized)
      } footer: {
        Text("Not affiliated with kino.pub.".localized)
      }

      Section {
        linkRow("Source Code", systemImage: "chevron.left.forwardslash.chevron.right", url: "https://github.com/je09/kinopub-mac-client")
        linkRow("Report a Problem", systemImage: "exclamationmark.bubble", url: "https://github.com/je09/kinopub-mac-client/issues/new")
        linkRow("Install Guide & FAQ", systemImage: "book", url: "https://github.com/je09/kinopub-mac-client/wiki")
      }
    }
    .navigationTitle("About".localized)
    .navigationBarTitleDisplayMode(.inline)
  }

  private var appVersionDescription: String {
    let info = Bundle.main.infoDictionary ?? [:]
    let base = "\(info["CFBundleShortVersionString"] as? String ?? "⚠️") (\(info["CFBundleVersion"] as? String ?? "⚠️"))"
    guard let revision = info["KinoPubGitRevision"] as? String,
          !revision.hasPrefix("$("), revision != "⚠️" else { return base }
    return "\(base) · \(revision)"
  }

  private func creditRow(_ role: String, name: String, url: String) -> some View {
    Link(destination: URL(string: url)!) {
      HStack {
        Text(role)
        Spacer(minLength: 12)
        Label(name, systemImage: "person.crop.circle")
      }
      .foregroundStyle(accent.color)
    }
  }

  private func linkRow(_ title: String, systemImage: String, url: String) -> some View {
    Link(destination: URL(string: url)!) {
      Label(title.localized, systemImage: systemImage)
        .foregroundStyle(accent.color)
    }
  }
}
#endif
