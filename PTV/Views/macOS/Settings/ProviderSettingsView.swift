//
//  ProviderSettingsView.swift
//  PTV
//
//  Multi-provider settings (ADR-0003): provider priority order, bookmark mirroring, and optional
//  Anime365 account connection. Presentation renders the reorder control and the session status;
//  the store owns the persisted order and the per-provider session.
//

import SwiftUI
import PTVDomain

struct ProviderSettingsView: View {
  @ObservedObject private var preferences: ProviderPreferenceStore
  @ObservedObject private var accounts: ProviderAccounts
  private let animeConfig: Anime365Config
  @State private var anime365AppID: String = ""
  @State private var connectError: String?
  @State private var isConnecting = false
  @State private var showCredentialsPrompt = false
  @State private var pendingProvider: ProviderID?
  @State private var email = ""
  @State private var password = ""

  init(
    preferences: ProviderPreferenceStore,
    accounts: ProviderAccounts,
    animeConfig: Anime365Config
  ) {
    self.preferences = preferences
    self.accounts = accounts
    self.animeConfig = animeConfig
  }

  var body: some View {
    Form {
      Section {
        ForEach(preferences.orderedProviders, id: \.self) { provider in
          HStack {
            Text(provider.displayName)
            Spacer()
            if preferences.orderedProviders.count > 1 {
              moveButtons(for: provider)
            }
          }
        }
      } header: {
        Text("Priority".localized)
      } footer: {
        Text("Titles from higher-priority providers show first in search and shelves.".localized)
      }

      Section {
        TextField("App ID".localized, text: $anime365AppID)
#if os(macOS)
          .textFieldStyle(.roundedBorder)
#else
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
#endif
          .onAppear { anime365AppID = animeConfig.appID() }
          .onSubmit { animeConfig.setAppID(anime365AppID) }
      } header: {
        Text("Anime365 API".localized)
      } footer: {
        Text("The registered API-client id from smotret-anime.app/api/clients. Needed to connect an Anime365 account.".localized)
      }

      Section {
        Toggle(
          "Save to a provider that supports bookmarks".localized,
          isOn: Binding(
            get: { preferences.mirrorsBookmarksToCapableProvider },
            set: { preferences.setMirrorsBookmarks($0) }))
      } header: {
        Text("Bookmarks".localized)
      } footer: {
        Text("Anime365 has no bookmarks API; when enabled, bookmarked titles are also added on a provider that supports them.".localized)
      }

      Section {
        ForEach(preferences.orderedProviders, id: \.self) { provider in
          accountRow(for: provider)
        }
      } header: {
        Text("Accounts".localized)
      } footer: {
        if preferences.orderedProviders.contains(.anime365) {
          Text("Experimental: Anime365 connection is a preview feature and may change or break.".localized)
        }
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .navigationTitle("Sources".localized)
#if os(iOS)
    .navigationBarTitleDisplayMode(.inline)
    .toolbarBackground(Color.PTV.background, for: .navigationBar)
    .toolbarBackground(.visible, for: .navigationBar)
    .toolbarColorScheme(.dark, for: .navigationBar)
#endif
    .alert("Connection failed".localized, isPresented: Binding(
      get: { connectError != nil },
      set: { if !$0 { connectError = nil } }
    )) {
      Button("OK".localized) { connectError = nil }
    } message: {
      Text(connectError ?? "")
    }
    .alert("Connect Anime365".localized, isPresented: $showCredentialsPrompt) {
      TextField("Email", text: $email)
      SecureField("Password", text: $password)
      Button("Connect".localized) {
        performConnect()
      }
      Button("Cancel".localized, role: .cancel) {
        pendingProvider = nil
        email = ""
        password = ""
      }
    } message: {
      Text("Sign in on smotret-anime.com to link your account.".localized)
    }
    .task { await accounts.loadSessions() }
  }

  @ViewBuilder
  private func accountRow(for provider: ProviderID) -> some View {
    let status = accounts.status(for: provider)
#if os(iOS)
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(provider.displayName)
        Spacer()
        switch status {
        case .authorized:
          Label("Connected".localized, systemImage: "checkmark.circle.fill")
            .font(.subheadline)
            .foregroundStyle(.green)
        case .expired:
          Label("Session expired".localized, systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline)
            .foregroundStyle(.orange)
        case .unauthorized:
          Text("Not connected".localized)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
      }

      switch status {
      case .authorized:
        Button("Disconnect".localized, role: .destructive) {
          Task { await accounts.disconnect(provider) }
        }
      case .expired:
        Button("Reconnect".localized) { connect(provider) }
          .buttonStyle(.borderedProminent)
      case .unauthorized:
        if accounts.canConnect(provider) {
          Button("Connect".localized) { connect(provider) }
            .buttonStyle(.borderedProminent)
        }
      }
    }
    .padding(.vertical, 4)
#else
    HStack {
      Text(provider.displayName)
      Spacer()
      switch status {
      case .authorized:
        Label("Connected".localized, systemImage: "checkmark.circle.fill")
          .foregroundStyle(Color.accentColor)
        Button("Disconnect".localized) {
          Task { await accounts.disconnect(provider) }
        }
      case .expired:
        Label("Session expired".localized, systemImage: "exclamationmark.triangle.fill")
          .foregroundStyle(.orange)
        Button("Reconnect".localized) { connect(provider) }
      case .unauthorized:
        if accounts.canConnect(provider) {
          Button("Connect".localized) { connect(provider) }
        }
      }
    }
#endif
  }

  private func connect(_ provider: ProviderID) {
    guard !isConnecting else { return }
    pendingProvider = provider
    if accounts.requiresCredentialsConnect(provider) {
      showCredentialsPrompt = true
    } else {
      isConnecting = true
      Task {
        defer { isConnecting = false }
        do {
          try await accounts.connect(provider)
        } catch {
          connectError = error.localizedDescription
        }
      }
    }
  }

  private func performConnect() {
    guard !isConnecting else { return }
    guard pendingProvider != nil else { return }
    isConnecting = true
    Task {
      defer { isConnecting = false }
      do {
        // Only the credential-connectable provider (Anime365) reaches this prompt.
        try await accounts.connectWithCredentials(email: email, password: password)
        pendingProvider = nil
        email = ""
        password = ""
      } catch {
        connectError = error.localizedDescription
        // Credentials are transient — never keep them after a failed attempt.
        password = ""
      }
    }
  }

  @ViewBuilder
  private func moveButtons(for provider: ProviderID) -> some View {
    let index = preferences.orderedProviders.firstIndex(of: provider) ?? 0
    HStack(spacing: 4) {
      Button {
        preferences.move(provider, to: index - 1)
      } label: {
        Image(systemName: "arrow.up")
      }
      .disabled(index == 0)
      .buttonStyle(.borderless)
#if os(iOS)
      .frame(width: 44, height: 44)
#endif

      Button {
        preferences.move(provider, to: index + 1)
      } label: {
        Image(systemName: "arrow.down")
      }
      .disabled(index == preferences.orderedProviders.count - 1)
      .buttonStyle(.borderless)
#if os(iOS)
      .frame(width: 44, height: 44)
#endif
    }
  }
}
