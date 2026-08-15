//
//  Anime365ProviderAssembly.swift
//  KinoPubAppleClient
//
//  Composition of the Anime365 provider stack (M6): transport client, token storage, data
//  adapters, authentication, and the per-provider session. Lives in Services so AppDependencies
//  stays a thin wiring point.
//

import Foundation
import Anime365Backend
import Anime365Data
import KinoPubDomain

/// Fixed Anime365 endpoints (validated URLs; the fallbacks are unreachable).
nonisolated enum Anime365Endpoint {
  static let baseURL = URL(string: "https://smotret-anime.app/api")
    ?? URL(fileURLWithPath: "/")
  static let loginURL = URL(string: "https://smotret-anime.app/users/login")
    ?? URL(fileURLWithPath: "/")
}

/// Feeds the transport client the stored provider token (never held by the client).
nonisolated struct Anime365TokenProvider: AccessTokenProviding {
  let store: any SessionTokenStoring
  func accessToken() async throws -> String? {
    await store.token(for: .anime365)
  }
}

/// Opens the web login page and gives the user a window to complete the browser session.
nonisolated struct WebLoginOpener: WebLoginOpening {
  let openURL: @Sendable (URL) -> Void

  func openLoginAndWait(_ url: URL) async -> Bool {
    openURL(url)
    // No callback channel yet: wait for the user to finish in the browser, then authorize() fetches
    // the fresh token. A short fixed window keeps the flow responsive on cancel.
    try? await Task.sleep(for: .seconds(60))
    return true
  }
}

/// The Anime365 provider stack, wired once in the composition root.
nonisolated struct Anime365Provider {
  let client: Anime365APIClient
  let catalog: Anime365CatalogAdapter
  let episodes: Anime365EpisodeAdapter
  let playback: Anime365PlaybackAdapter
  let authentication: any ProviderAuthentication

  init(
    session: URLSession,
    storage: KeychainStorage,
    openURL: @escaping @Sendable (URL) -> Void,
    appIDProvider: @escaping @Sendable () -> String
  ) {
    let tokenStore = SessionTokenStore(storage: storage)
    let client = Anime365APIClient(
      baseURL: Anime365Endpoint.baseURL,
      session: session,
      tokenProvider: Anime365TokenProvider(store: tokenStore))
    self.client = client
    self.catalog = Anime365CatalogAdapter(client: client)
    self.episodes = Anime365EpisodeAdapter(client: client)
    self.playback = Anime365PlaybackAdapter(client: client)
    self.authentication = Anime365AuthenticationAdapter(
      client: client,
      appIDProvider: appIDProvider,
      loginURL: Anime365Endpoint.loginURL,
      webLogin: WebLoginOpener(openURL: openURL),
      tokens: tokenStore)
  }
}
