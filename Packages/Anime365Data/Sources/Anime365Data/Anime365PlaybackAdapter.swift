import Foundation
import Anime365Backend
import KinoPubDomain

/// Anime365 playback: resolves a remote `PlaybackSource` for an episode/translation.
///
/// - With a translation: `/translations/embed/{id}` (payload shape is generic — the adapter
///   tolerantly extracts the rendition URL list from several common key paths).
/// - Without a translation: `/videos/{id}`.
/// - A 403 (no subscription) maps to the typed `.subscriptionRequired` state.
public struct Anime365PlaybackAdapter: PlaybackRepository {
  private let client: any HTTPClient

  public init(client: any HTTPClient) {
    self.client = client
  }

  public func playbackSource(
    for contentID: ContentID,
    episode: EpisodeID?,
    translation: TranslationID?
  ) async throws -> PlaybackSource {
    // Provider gate: this resolver must never run for another provider's content — the anime365
    // series ids overlap the kino.pub id space, so a kino.pub id would resolve a wrong series.
    guard contentID.provider == .anime365 else {
      throw MediaError.unavailable(contentID)
    }
    do {
      // Movies are whole-item playables with no episode id: resolve their single episode.
      let episodeID = try await Self.resolveEpisodeID(
        requested: episode, contentID: contentID, client: client)
      let resolved = try await resolveFiles(
        episodeID: episodeID, contentID: contentID, translation: translation)
      guard let first = resolved.files.first, let url = URL(string: first.httpURL) else {
        throw MediaError.unavailable(contentID)
      }
      return PlaybackSource(
        url: url,
        isRemote: true,
        subtitleURL: resolved.subtitleURL,
        audioLanguage: resolved.audioLanguage)
    } catch let error as MediaError {
      throw error
    } catch is CancellationError {
      throw MediaError.transport(.cancelled)
    } catch let error as APIError {
      throw MediaError.transport(Anime365CatalogAdapter.transportError(error))
    } catch {
      throw MediaError.transport(.unknown)
    }
  }

  /// An explicit episode id is used as-is. Whole-item playables (movies) carry no episode id: the
  /// series has a single episode (`type=movie`), so its first episode is resolved from `/episodes`.
  static func resolveEpisodeID(
    requested: EpisodeID?,
    contentID: ContentID,
    client: any HTTPClient
  ) async throws -> Int {
    if let requested = requested?.integerValue {
      return requested
    }
    guard let seriesID = contentID.integerValue else {
      throw MediaError.unavailable(contentID)
    }
    let episodes = try await client.performRequest(
      with: EpisodesListRequest(seriesId: seriesID),
      decodingType: ListEnvelope<Episode>.self).data
    guard let first = episodes.first?.id else {
      throw MediaError.unavailable(contentID)
    }
    return first
  }

  /// Resolves the rendition list from a translation's embed payload. When no translation is
  /// chosen, the first active translation for the series is used (a translation picker is a
  /// player-level concern). `/videos/{id}` is not used for playback — its urlList carries
  /// torrent magnets, not streams.
  private func resolveFiles(
    episodeID: Int,
    contentID: ContentID,
    translation: TranslationID?
  ) async throws -> (files: [PlaybackFile], subtitleURL: URL?, audioLanguage: String?) {
    let translationID: Int
    var audioLanguage: String?
    if let chosen = translation?.integerValue {
      translationID = chosen
      // Label the audio option from the chosen translation when its metadata is at hand (the
      // picker path resolves the list before calling).
    } else {
      guard let resolved = try? await resolveTranslation(
        episodeID: episodeID, contentID: contentID) else {
        throw MediaError.unavailable(contentID)
      }
      translationID = resolved.id
      audioLanguage = resolved.audioLanguage
    }
    let embed = try await client.performRequest(
      with: TranslationEmbedRequest(id: translationID),
      decodingType: Envelope<GenericData>.self).data
    let subtitleURL = Anime365PlaybackAdapter.subtitleURL(from: embed)
    return (Anime365PlaybackAdapter.files(from: embed), subtitleURL, audioLanguage)
  }

  /// Picks the default translation for an episode: a subtitled rendition first (the user's
  /// complaint is missing subs), then any active one. The series-wide `/translations` list omits
  /// some episodes, so the `/episodes/{id}` detail carries the complete set.
  private func resolveTranslation(
    episodeID: Int,
    contentID: ContentID
  ) async throws -> (id: Int, audioLanguage: String?) {
    let episode = try await client.performRequest(
      with: EpisodeDetailRequest(id: episodeID),
      decodingType: Envelope<Episode>.self).data
    let active = (episode.translations ?? []).filter { $0.isActive == 1 }
    guard let chosen = Self.preferredTranslation(among: active) else {
      throw MediaError.unavailable(contentID)
    }
    return (chosen.id, Self.audioLanguageLabel(for: chosen))
  }

  /// Direct-download renditions for an episode — the embed's `download` list (one URL per height),
  /// falling back to the `stream` list when no explicit download entries were provided.
  /// The playback path keeps the first stream URL (HLS-friendly); offline storage wants the direct
  /// file the site's download menu would save.
  public func downloadOptions(
    for contentID: ContentID,
    episode: EpisodeID?
  ) async throws -> [PlaybackFile] {
    guard contentID.provider == .anime365 else {
      throw MediaError.unavailable(contentID)
    }
    let episodeID = try await Self.resolveEpisodeID(
      requested: episode, contentID: contentID, client: client)
    let translation = try await resolveTranslation(episodeID: episodeID, contentID: contentID)
    let embed = try await client.performRequest(
      with: TranslationEmbedRequest(id: translation.id),
      decodingType: Envelope<GenericData>.self).data
    return Self.downloadableFiles(from: embed)
  }

  // MARK: - PlaybackRepository

  public func availableTranslations(
    for contentID: ContentID,
    episode: EpisodeID?
  ) async throws -> [ProviderTranslationOption] {
    guard contentID.provider == .anime365 else { return [] }
    let translations: [Translation]
    if let episodeID = episode?.integerValue {
      // The picker must only offer the CURRENT episode's renditions: the series-wide list omits
      // some episodes and mixes others' translations, so selecting one can start a wrong episode.
      let detail = try await client.performRequest(
        with: EpisodeDetailRequest(id: episodeID),
        decodingType: Envelope<Episode>.self).data
      translations = detail.translations ?? []
    } else {
      guard let seriesID = contentID.integerValue else { return [] }
      translations = try await client.performRequest(
        with: TranslationsListRequest(seriesId: seriesID),
        decodingType: ListEnvelope<Translation>.self).data
    }
    return translations
      .filter { $0.isActive == 1 }
      .compactMap { translation -> ProviderTranslationOption? in
        guard let id = TranslationID(provider: .anime365, integerValue: translation.id) else { return nil }
        return ProviderTranslationOption(
          id: id,
          kind: Self.kind(of: translation.type),
          typeLang: translation.typeLang,
          displayTitle: Self.displayTitle(for: translation))
      }
  }

  /// Stream-level failure codes per the Anime365 API docs: the embed endpoint requires an
  /// access_token from an account with an active subscription, so 403 means "not signed in or
  /// no active subscription"; 404 means the translation is gone. Other codes use the shared
  /// provider-neutral mapping.
  public func failureMessage(nsError: NSError?, statusCode: Int?) -> String {
    if statusCode == 403 || nsError?.code == NSURLErrorNoPermissionsToReadFile {
      return NSLocalizedString("Sign in with an active subscription is required to watch this title.", comment: "Playback failure")
    }
    if statusCode == 404 {
      return NSLocalizedString("This translation is no longer available on Anime365.", comment: "Playback failure")
    }
    return PlaybackFailureMessage.text(nsError: nsError, statusCode: statusCode)
  }

  /// The API's own rendition name — the studio/fansub ("Оканэ", "NetFlix") — with a language
  /// prefix ("RU:", "ENG:"), falling back to the translation title and finally a type-derived label.
  static func displayTitle(for translation: Translation) -> String {
    let prefix = Self.languagePrefix(translation.typeLang)
    let authors = translation.authorsSummary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !authors.isEmpty { return prefix + authors }
    let title = translation.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if !title.isEmpty { return prefix + title }
    return displayTitle(kind: kind(of: translation.type), typeLang: translation.typeLang)
  }

  /// "RU:" / "ENG:" / "JAP:" prefix from the ISO language code.
  static func languagePrefix(_ typeLang: String?) -> String {
    switch (typeLang ?? "").lowercased() {
    case "ru": return "RU: "
    case "en": return "ENG: "
    case "ja": return "JAP: "
    default: return (typeLang ?? "").uppercased().isEmpty ? "" : (typeLang ?? "").uppercased() + ": "
    }
  }

  /// Provider-neutral role from the anime365 type string ("sub*" / "voice*" / "raw").
  static func kind(of type: String?) -> ProviderTranslationKind {
    let type = type ?? ""
    if type.hasPrefix("sub") { return .subtitles }
    if type.hasPrefix("voice") { return .dubbing }
    return .original
  }

  /// Human-readable rendition label ("Русские субтитры", "English dub", "Оригинал (Японский)").
  static func displayTitle(kind: ProviderTranslationKind, typeLang: String?) -> String {
    let language = Self.languageName(typeLang ?? "")
    let suffix = language.map { " (\($0))" } ?? ""
    switch kind {
    case .subtitles:
      if typeLang == "ru" { return "Русские субтитры" }
      if typeLang == "en" { return "English subtitles" }
      return "Субтитры" + suffix
    case .dubbing:
      if typeLang == "ru" { return "Русская озвучка" }
      if typeLang == "en" { return "English dub" }
      return "Озвучка" + suffix
    case .original:
      return "Оригинал" + suffix
    }
  }

  public func subtitleData(for url: URL) async throws -> Data? {
    // The VTT endpoint accepts the access token as a query param (verified live: it returns the
    // WebVTT payload; the site session cookie is not required for the /translations/vtt endpoint).
    let token = try await client.accessToken()
    var finalURL = url
    if let token, !token.isEmpty,
       var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
      components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: "access_token", value: token)]
      if let updated = components.url { finalURL = updated }
    }
    return try await client.performSiteRequest(url: finalURL)
  }

  /// Prefers an active Russian-subtitled rendition (the app UI is Russian), then any subtitled
  /// rendition, then the first active one. A translation picker is a player-level concern.
  static func preferredTranslation(among translations: [Translation]) -> Translation? {
    let active = translations.filter { $0.isActive == 1 }
    if let subRu = active.first(where: { $0.type == "subRu" }) {
      return subRu
    }
    if let sub = active.first(where: { ($0.type ?? "").hasPrefix("sub") }) {
      return sub
    }
    return active.first
  }

  /// The stream's audio language: dubbing for voice translations, the original for sub/raw. The
  /// mp4 track carries no language tag, so the player labels its audio option from here.
  static func audioLanguageLabel(for translation: Translation) -> String? {
    let type = translation.type ?? ""
    let lang = translation.typeLang ?? ""
    if type.hasPrefix("sub") {
      // Subtitled renditions keep the original audio track.
      return Self.languageName("ja") // anime originals are Japanese
    }
    return Self.languageName(lang)
  }

  private static func languageName(_ code: String) -> String? {
    switch code.lowercased() {
    case "ru": return "Русский"
    case "en": return "English"
    case "ja": return "Японский"
    case "er": return nil
    default: return code.isEmpty ? nil : code
    }
  }

  /// The embed carries a WebVTT subtitle endpoint (`subtitlesVttUrl`). The endpoint is protected
  /// by the site session cookie (the access token returns the login page), so the app fetches the
  /// bytes via `subtitleData(for:)` and serves them to the player from a local file.
  static func subtitleURL(from payload: GenericData) -> URL? {
    guard let value = payload.string(keyPath: "subtitlesVttUrl") else { return nil }
    if value.hasPrefix("http") { return URL(string: value) }
    return URL(string: "https://smotret-anime.com")?.appendingPathComponent(value)
  }

  // MARK: - Tolerant embed decoding

  /// The embed payload is an opaque object; extract URL lists from the common shapes:
  /// `{ video: { urlList: [...] } }`, `{ urlList: [...] }`, `{ videos: [{ urlList: [...] }] }`
  /// (older/assumed), and the live shape `{ stream: [{ height, urls: [...] }], download: [{ height, url }] }`.
  /// The playback path wants the first stream rendition (the ordering below keeps stream URLs
  /// ahead of the download list).
  static func files(from payload: GenericData) -> [PlaybackFile] {
    let urlLists: [[String]] = payload.stringList(
      keyPaths: ["video.urlList", "urlList", "videos.urlList", "stream.urls", "download.url"])
    return urlLists.flatMap { $0 }.enumerated().map { index, url in
      PlaybackFile(
        quality: "video-\(index)",
        qualityID: index,
        width: 0,
        height: 0,
        filePath: nil,
        httpURL: url,
        hls4URL: nil)
    }
  }

  /// Offline-download renditions: the live embed carries a `download` list — `[{ height, url }]`,
  /// the same files the site's Download menu stores. Falls back to the stream list when the embed
  /// has no explicit download entries. Label the quality by height when available.
  static func downloadableFiles(from payload: GenericData) -> [PlaybackFile] {
    let urls = payload.stringList(keyPaths: ["download.url"]).flatMap { $0 }
    let heights = payload.intList(keyPath: "download.height")
    guard !urls.isEmpty else { return files(from: payload) }
    return urls.enumerated().compactMap { index, url in
      let height = index < heights.count ? heights[index] : 0
      return PlaybackFile(
        quality: height > 0 ? "\(height)p" : "Download",
        qualityID: index,
        width: 0,
        height: height,
        filePath: nil,
        httpURL: url,
        hls4URL: nil)
    }
  }
}

/// Minimal tolerant JSON container for the generic embed response.
public struct GenericData: Decodable, Sendable {
  private let storage: [String: JSONValue]

  public init(from decoder: any Decoder) throws {
    storage = try decoder.singleValueContainer().decode([String: JSONValue].self)
  }

  /// Extracts a single string along a dotted key path (e.g. "subtitlesVttUrl").
  func string(keyPath: String) -> String? {
    let keys = keyPath.split(separator: ".")
    guard let node = keys.first, let value = storage[String(node)] else { return nil }
    let final = keys.dropFirst().reduce(value) { partial, key in
      guard case .object(let dict) = partial else { return partial }
      return dict[String(key)] ?? partial
    }
    guard case .string(let string) = final else { return nil }
    return string
  }

  /// Extracts integer fields from an array of objects (e.g. `download[].height` → [1080, 720]).
  func intList(keyPath: String) -> [Int] {
    let keys = keyPath.split(separator: ".")
    guard let node = keys.first, let value = storage[String(node)] else { return [] }
    let rest = keys.dropFirst()
    let final = rest.reduce(value) { partial, key in
      guard case .object(let dict) = partial else { return partial }
      return dict[String(key)] ?? partial
    }
    guard case .array(let items) = final else { return [] }
    return items.compactMap { item -> Int? in
      guard case .object(let dict) = item else { return nil }
      for value in dict.values {
        if case .number(let number) = value { return Int(number) }
      }
      return nil
    }
  }

  /// Extracts string arrays along dotted key paths (e.g. "video.urlList"). Supports two shapes:
  /// a direct array of strings (`stream[].urls` → for each object, its `urls`), and a plain array.
  func stringList(keyPaths: [String]) -> [[String]] {
    keyPaths.compactMap { keyPath in
      let keys = keyPath.split(separator: ".")
      guard let node = keys.first, let value = storage[String(node)] else { return nil }
      let rest = keys.dropFirst()
      let final = rest.reduce(value) { partial, key in
        guard case .object(let dict) = partial else { return partial }
        return dict[String(key)] ?? partial
      }
      switch final {
      case .array(let items):
        // Plain `["a", "b"]`.
        let strings = items.compactMap { item -> String? in
          guard case .string(let string) = item else { return nil }
          return string
        }
        if !strings.isEmpty || items.isEmpty { return strings }
        // Array of objects: `[{ "urls": ["a"] }, ...]` (stream) or `[{ "url": "a" }, ...]` (download).
        return items.compactMap { item -> String? in
          guard case .object(let dict) = item else { return nil }
          for value in dict.values {
            if case .array(let urls) = value {
              let urlStrings = urls.compactMap { url -> String? in
                guard case .string(let string) = url else { return nil }
                return string
              }
              if !urlStrings.isEmpty { return urlStrings.first }
            } else if case .string(let string) = value {
              return string
            }
          }
          return nil
        }
      default:
        return nil
      }
    }
  }
}

/// Flexible JSON value for tolerant decoding of provider payloads.
public enum JSONValue: Decodable, Sendable {
  case string(String)
  case number(Double)
  case bool(Bool)
  case object([String: JSONValue])
  case array([JSONValue])
  case null

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let string = try? container.decode(String.self) {
      self = .string(string)
    } else if let number = try? container.decode(Double.self) {
      self = .number(number)
    } else if let bool = try? container.decode(Bool.self) {
      self = .bool(bool)
    } else if let array = try? container.decode([JSONValue].self) {
      self = .array(array)
    } else if let object = try? container.decode([String: JSONValue].self) {
      self = .object(object)
    } else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
    }
  }
}
