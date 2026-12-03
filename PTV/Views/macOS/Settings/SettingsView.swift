//
//  SettingsView.swift
//  PTV
//

import SwiftUI
#if canImport(AppKit)
import AppKit
#endif
import PTVKit
import PTVUI

/// Mirrors the macOS 26 System Settings chrome: a Liquid Glass sidebar (icons + titles)
/// with a detail pane on the right. Built on `NavigationSplitView` — the same structure
/// the main window uses — so the sidebar toggle can be removed without breaking layout
/// (TabView + `.sidebarAdaptable` has no way to drop that button on macOS 26).
struct SettingsView: View {
  @EnvironmentObject private var windowSettings: WindowSettings
  @EnvironmentObject private var appearance: AppearanceSettings
  @EnvironmentObject private var homeSettings: HomeBrowseSettings
  @Environment(\.featureFactories) private var injectedFeatures
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @StateObject private var model: PreferencesSettingsModel
  @State private var cacheBytes = 0
  @State private var showStorage = false
  @State private var selection: SettingsPane? = .appearance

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
    Group {
#if os(iOS)
      mobileSettings
#else
      desktopSettings
#endif
    }
    .onChange(of: model.experimentalFeaturesEnabled) { enabled in
      if !enabled, selection == .sources { selection = .general }
    }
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

#if os(iOS)
  @ViewBuilder
  private var mobileSettings: some View {
    if let pane = requestedMobilePane {
      mobileDetailPane(pane)
        .navigationTitle(pane.title.localized)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    } else {
      List {
        ForEach(visiblePanes) { pane in
          NavigationLink {
            mobileDetailPane(pane)
              .navigationTitle(pane.title.localized)
              .navigationBarTitleDisplayMode(.inline)
          } label: {
            Label(pane.title.localized, systemImage: pane.icon)
          }
        }
      }
      .navigationTitle("Settings".localized)
      .toolbar(.hidden, for: .tabBar)
    }
  }

  private var requestedMobilePane: SettingsPane? {
    ProcessInfo.processInfo.environment["PTV_LAYOUT_SETTINGS_PANE"]
      .flatMap(SettingsPane.init(rawValue:))
  }

  @ViewBuilder
  private func mobileDetailPane(_ pane: SettingsPane) -> some View {
    switch pane {
    case .appearance: appearanceSettings
    case .general: generalSettings
    case .sources: ProviderSettingsView(
      preferences: features.providerPreferenceStore,
      accounts: features.providerAccounts,
      animeConfig: features.animeConfig)
    case .storage: storageSettings
    case .about: aboutSettings
    }
  }
#else
  private var desktopSettings: some View {
    NavigationSplitView {
      List(selection: $selection) {
        ForEach(visiblePanes) { pane in
          Label(pane.title.localized, systemImage: pane.icon)
            .tag(pane)
        }
      }
      .listStyle(.sidebar)
      .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 240)
    } detail: {
      detailPane
    }
    .task { SettingsWindowChrome.apply() }
    .frame(minWidth: 620, idealWidth: 720, maxWidth: 880, minHeight: 440, idealHeight: 520, maxHeight: 720)
  }

  @ViewBuilder
  private var detailPane: some View {
    switch selection ?? .appearance {
    case .appearance: appearanceSettings
    case .general: NavigationStack { generalSettings }
    case .sources: ProviderSettingsView(
      preferences: features.providerPreferenceStore,
      accounts: features.providerAccounts,
      animeConfig: features.animeConfig)
    case .storage: storageSettings
    case .about: aboutSettings
    }
  }
#endif

  private var visiblePanes: [SettingsPane] {
    SettingsPane.allCases.filter { $0 != .sources || model.experimentalFeaturesEnabled }
  }

  private var appearanceSettings: some View {
    Form {
      Section("Accent color".localized) { accentSwatches }
#if os(macOS)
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
#endif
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
#if os(macOS)
        Toggle("AlwaysOnTop".localized, isOn: $windowSettings.alwaysOnTop)
#endif
        NavigationLink("Device settings".localized) {
          DeviceSettingsView(model: features.profile.makeDeviceSettingsModel())
        }
      }

      Section("Experimental".localized) {
        Toggle(
          "Enable experimental features".localized,
          isOn: Binding(
            get: { model.experimentalFeaturesEnabled },
            set: { model.setExperimentalFeaturesEnabled($0) }))
        Text("Show experimental features. Note that they may be unfinished or buggy.".localized)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .formStyle(.grouped)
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
          name: "Kirill Kunst",
          url: "https://github.com/leoru/kinopub-apple-client")
        creditRow(
          role: "Major contributor".localized,
          name: "Dungeon Master",
          url: "https://github.com/dungeon-master-xx/kinopub-apple-client")
        creditRow(
          role: "Maintainer".localized,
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
    let info = Bundle.main.infoDictionary ?? [:]
    let base = "\(info["CFBundleShortVersionString"] as? String ?? "⚠️") (\(info["CFBundleVersion"] as? String ?? "⚠️"))"
    guard let revision = info["KinoPubGitRevision"] as? String,
          !revision.hasPrefix("$("), revision != "⚠️" else { return base }
    return "\(base) · \(revision)"
  }

  @ViewBuilder
  private func creditRow(role: String, name: String, url: String) -> some View {
    if let url = URL(string: url) {
#if os(iOS)
      Link(destination: url) {
        HStack {
          Text(role)
          Spacer(minLength: 12)
          Label(name, systemImage: "person.crop.circle")
        }
        .foregroundStyle(appearance.accent.color)
      }
#else
      Link(destination: url) {
        LabeledContent {
          Label(name, systemImage: "person.crop.circle")
        } label: {
          Text(role)
        }
        .foregroundStyle(appearance.accent.color)
      }
#endif
    }
  }

  @ViewBuilder
  private func linkRow(_ title: String, systemImage: String, url: String) -> some View {
    if let url = URL(string: url) {
      Link(destination: url) {
        Label(title.localized, systemImage: systemImage)
          .foregroundStyle(appearance.accent.color)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }

  private func refreshCacheUsage() {
    cacheBytes = imageCache.diskUsageBytes()
  }
}

/// Removes the sidebar toggle from the SwiftUI-owned Settings toolbar **without replacing the
/// NSToolbar** (replacing it breaks the KVO observers SwiftUI installs on the window). The
/// Settings scene's window has a stable identifier, and the toggle is a plain toolbar item that
/// can be dropped in place; forcing `.unified` keeps the sidebar wrapping the traffic lights
/// exactly like System Settings.
private enum SettingsWindowChrome {
  static func apply() {
#if os(macOS)
    guard let window = NSApp.windows.first(where: {
      $0.identifier?.rawValue == "com_apple_SwiftUI_Settings_window"
    }) else { return }

    window.toolbarStyle = .unified
    guard let toolbar = window.toolbar else { return }
    let toggleID = "com.apple.SwiftUI.navigationSplitView.toggleSidebar"
    let index = toolbar.items.firstIndex { $0.itemIdentifier.rawValue == toggleID }
    if let index { toolbar.removeItem(at: index) }
#endif
  }
}

/// Identifies the System-Settings-style sidebar panes.
private enum SettingsPane: String, CaseIterable, Hashable, Identifiable {
  case appearance, general, sources, storage, about

  var id: String { rawValue }

  var title: String {
    switch self {
    case .appearance: "Appearance"
    case .general: "General"
    case .sources: "Sources"
    case .storage: "Storage"
    case .about: "About"
    }
  }

  var icon: String {
    switch self {
    case .appearance: "paintbrush"
    case .general: "gearshape"
    case .sources: "globe"
    case .storage: "internaldrive"
    case .about: "info.circle"
    }
  }
}
