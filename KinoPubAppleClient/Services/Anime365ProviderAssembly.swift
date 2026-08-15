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
///
/// The OpenAPI docs list `smotret-anime.app/api`, but that host is dead (DNS resolves, no HTTP
/// response). The live API is served on the site domain `smotret-anime.com/api` (alias of
/// anime365.ru / smotret-anime-365.ru).
nonisolated enum Anime365Endpoint {
  /// API base: https://smotret-anime.com/api
  static let baseURL = URL(string: "https://smotret-anime.com/api")
    ?? URL(fileURLWithPath: "/")
  /// Site root (no `/api` prefix) for animelist forms and catalog pages.
  static let siteBaseURL = URL(string: "https://smotret-anime.com")
    ?? URL(fileURLWithPath: "/")
}

/// Feeds the transport client the stored provider token (never held by the client).
nonisolated struct Anime365TokenProvider: AccessTokenProviding {
  let store: any SessionTokenStoring
  func accessToken() async throws -> String? {
    await store.token(for: .anime365)
  }
}

/// Transient holder for the site credentials entered in Settings. Cleared after authorize() reads
/// them; never persisted.
actor Anime365CredentialsBox: CredentialsProviding {
  private var stored: (email: String, password: String)?

  func set(email: String, password: String) {
    stored = (email, password)
  }

  func clear() {
    stored = nil
  }

  func credentials() async -> (email: String, password: String)? {
    defer { stored = nil }
    return stored
  }
}

/// The Anime365 provider stack, wired once in the composition root.
nonisolated struct Anime365Provider {
  let client: Anime365APIClient
  let siteClient: Anime365APIClient
  let catalog: Anime365CatalogAdapter
  let episodes: Anime365EpisodeAdapter
  let playback: Anime365PlaybackAdapter
  let favorites: Anime365FavoritesRepository
  /// Animelist status sync (site form, uses the session cookie from /api/login).
  let animelist: Anime365AnimelistRepository
  /// Watching feeds + the per-series watched counts (animelist-driven).
  let watching: Anime365WatchingRepository
  let authentication: any ProviderAuthentication
  /// Transient site credentials for the login form.
  let credentialsBox: Anime365CredentialsBox

  init(
    session: URLSession,
    storage: KeychainStorage,
    appIDProvider: @escaping @Sendable () -> String
  ) {
    let tokenStore = SessionTokenStore(storage: storage)
    let client = Anime365APIClient(
      baseURL: Anime365Endpoint.baseURL,
      session: session,
      tokenProvider: Anime365TokenProvider(store: tokenStore))
    // The animelist status form lives on the site root and authenticates via the session cookie
    // that /api/login set in the shared URLSession cookie store.
    let siteClient = Anime365APIClient(
      baseURL: Anime365Endpoint.siteBaseURL,
      session: session,
      tokenProvider: nil)
    self.client = client
    self.siteClient = siteClient
    self.animelist = Anime365AnimelistRepository(siteClient: siteClient)
    let watching = Anime365WatchingRepository(
      client: client, siteClient: siteClient, animelist: animelist)
    self.watching = watching
    self.catalog = Anime365CatalogAdapter(
      client: client,
      watchedCounts: { [watching] in (try? await watching.watchedCounts()) ?? [:] })
    self.episodes = Anime365EpisodeAdapter(client: client)
    self.playback = Anime365PlaybackAdapter(client: client)
    self.favorites = Anime365FavoritesRepository(client: client)
    let credentialsBox = Anime365CredentialsBox()
    self.credentialsBox = credentialsBox
    self.authentication = Anime365AuthenticationAdapter(
      client: client,
      appIDProvider: appIDProvider,
      credentials: credentialsBox,
      tokens: tokenStore)
  }
}
