//
//  SettingsView.swift
//  KinoPubAppleClient
//

import SwiftUI
import KinoPubKit
import KinoPubUI

struct SettingsView: View {
  @EnvironmentObject private var windowSettings: WindowSettings
  @EnvironmentObject private var appearance: AppearanceSettings
  @EnvironmentObject private var homeSettings: HomeBrowseSettings
  @EnvironmentObject private var authState: AuthState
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

  var body: some View {
    TabView {
      appearanceSettings
        .tabItem { Label("Appearance".localized, systemImage: "paintbrush") }

      NavigationStack { generalSettings }
        .tabItem { Label("General".localized, systemImage: "gearshape") }

      ProviderSettingsView(
        preferences: features.providerPreferenceStore,
        accounts: ProviderAccounts(
          authState: authState,
          sessions: features.providerSessionStore))
        .tabItem { Label("Sources".localized, systemImage: "globe") }

      storageSettings
        .tabItem { Label("Storage".localized, systemImage: "internaldrive") }

      aboutSettings
        .tabItem { Label("About".localized, systemImage: "info.circle") }
    }
    .padding(20)
    .frame(
      minWidth: 540,
      idealWidth: 620,
      maxWidth: 760,
      minHeight: 440,
      idealHeight: 520,
      maxHeight: 700)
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

  private var appearanceSettings: some View {
    Form {
      Section("Accent color".localized) { accentSwatches }
      Section("Sidebar".localized) {
        Picker("Background".localized, selection: $appearance.sidebarAppearance) {
          ForEach(SidebarAppearance.allCases) { Text($0.title.localized).tag($0) }
        }
        .pickerStyle(.segmented)

        Picker("Icons".localized, selection: $appearance.sidebarIcons) {
          ForEach(SidebarIconStyle.allCases) { Text($0.title.localized).tag($0) }
        }

        Picker("Density".localized, selection: $appearance.sidebarDensity) {
          ForEach(SidebarDensity.allCases) { Text($0.title.localized).tag($0) }
        }
        .pickerStyle(.segmented)

        Toggle("Show section headers".localized, isOn: $appearance.showsSectionHeaders)
      }
      Section {
        HStack {
          Spacer()
          Button("Restore Defaults".localized) { appearance.reset() }
        }
      }
    }
    .formStyle(.grouped)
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
        .help(accent.title.localized)
        .accessibilityLabel(accent.title.localized)
        .accessibilityAddTraits(appearance.accent == accent ? .isSelected : [])
      }
      Spacer()
      Text(appearance.accent.title.localized).foregroundStyle(.secondary)
    }
  }

  private var generalSettings: some View {
    Form {
      Section("Playback".localized) {
        HStack {
          Text("Maximum Quality".localized)
          Spacer()
          Picker("", selection: Binding(
            get: { model.streamQuality },
            set: { model.changeStreamQuality(to: $0) }
          )) {
            ForEach(StreamQuality.allCases) { Text($0.title).tag($0) }
          }
          .labelsHidden()
        }
      }

      Section("Language".localized) {
        HStack {
          Text("Select Language".localized)
          Spacer()
          Picker("", selection: $model.selectedLanguage) {
            ForEach(model.availableLanguages.keys.sorted(), id: \.self) { key in
              Text(model.availableLanguages[key, default: key]).tag(key)
            }
          }
          .labelsHidden()
          .onChange(of: model.selectedLanguage) { model.changeLanguage(to: $0) }
        }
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
        Toggle("AlwaysOnTop".localized, isOn: $windowSettings.alwaysOnTop)
        NavigationLink("Device settings".localized) {
          DeviceSettingsView(model: features.profile.makeDeviceSettingsModel())
        }
      }
    }
    .formStyle(.grouped)
    .navigationTitle("General".localized)
  }

  private var storageSettings: some View {
    Form {
      Section {
        Button("Storage".localized) { showStorage = true }
        LabeledContent(
          "Image cache".localized,
          value: Int64(cacheBytes).formatted(.byteCount(style: .file)))
        HStack {
          Spacer()
          Button("Clear image cache".localized) {
            imageCache.clear()
            refreshCacheUsage()
          }
          .disabled(cacheBytes == 0)
        }
      }
    }
    .formStyle(.grouped)
  }

  private var aboutSettings: some View {
    Form {
      Section {
        LabeledContent(
          "App version".localized,
          value: appVersionDescription)
      }

      Section {
        creditRow(
          role: "Original author".localized,
          name: "Kirill Kunst (leoru)",
          url: "https://github.com/leoru/kinopub-apple-client")
        creditRow(
          role: "Developer".localized,
          name: "Dungeon Master",
          url: "https://github.com/dungeon-master-xx/kinopub-apple-client")
        creditRow(
          role: "Current maintainer".localized,
          name: "je09",
          url: "https://github.com/je09/kinopub-mac-client")
      } header: {
        Text("Credits".localized)
      } footer: {
        Text("Not affiliated with kino.pub.".localized)
      }

      Section {
        linkRow(
          "Source Code", systemImage: "chevron.left.forwardslash.chevron.right",
          url: "https://github.com/je09/kinopub-mac-client")
        linkRow(
          "Report a Problem", systemImage: "exclamationmark.bubble",
          url: "https://github.com/je09/kinopub-mac-client/issues/new")
        linkRow(
          "Install Guide & FAQ", systemImage: "book",
          url: "https://github.com/je09/kinopub-mac-client/wiki")
      }
    }
    .formStyle(.grouped)
  }

  private var appVersionDescription: String {
    let base = "\(Bundle.main.appVersionLong) (\(Bundle.main.appBuild))"
    return Bundle.main.gitRevision.map { "\(base) · \($0)" } ?? base
  }

  @ViewBuilder
  private func creditRow(role: String, name: String, url: String) -> some View {
    if let url = URL(string: url) {
      Link(destination: url) {
        LabeledContent(role) {
          Label(name, systemImage: "person.circle")
        }
      }
    }
  }

  @ViewBuilder
  private func linkRow(_ title: String, systemImage: String, url: String) -> some View {
    if let url = URL(string: url) {
      Link(destination: url) {
        Label(title.localized, systemImage: systemImage)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }

  private func refreshCacheUsage() {
    cacheBytes = imageCache.diskUsageBytes()
  }
}
