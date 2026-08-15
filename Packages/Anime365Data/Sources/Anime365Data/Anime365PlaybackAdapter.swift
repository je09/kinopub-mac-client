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
    do {
      // Movies are whole-item playables with no episode id: resolve their single episode.
      let episodeID = try await Self.resolveEpisodeID(
        requested: episode, contentID: contentID, client: client)
      let resolved = try await resolveFiles(
        episodeID: episodeID, contentID: contentID, translation: translation)
      guard let first = resolved.files.first, let url = URL(string: first.httpURL) else {
        throw MediaError.unavailable(contentID)
      }
      return PlaybackSource(url: url, isRemote: true, subtitleURL: resolved.subtitleURL)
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
  ) async throws -> (files: [PlaybackFile], subtitleURL: URL?) {
    let translationID: Int
    if let chosen = translation?.integerValue {
      translationID = chosen
    } else if let seriesID = contentID.integerValue {
      let translations = try await client.performRequest(
        with: TranslationsListRequest(seriesId: seriesID),
        decodingType: ListEnvelope<Translation>.self).data
      // Any active translation (a translation picker is a player-level concern).
      guard let defaultID = translations.first(where: { $0.isActive == 1 })?.id else {
        throw MediaError.unavailable(contentID)
      }
      translationID = defaultID
    } else {
      throw MediaError.unavailable(contentID)
    }
    let embed = try await client.performRequest(
      with: TranslationEmbedRequest(id: translationID),
      decodingType: Envelope<GenericData>.self).data
    let subtitleURL = try await Anime365PlaybackAdapter.subtitleURL(from: embed, client: client)
    return (Anime365PlaybackAdapter.files(from: embed), subtitleURL)
  }

  /// The embed carries a WebVTT subtitle endpoint (`subtitlesVttUrl`); AVFoundation fetches it
  /// directly, so the access token must be embedded in the URL.
  static func subtitleURL(
    from payload: GenericData,
    client: any HTTPClient
  ) async throws -> URL? {
    guard let value = payload.string(keyPath: "subtitlesVttUrl"),
          let base = value.hasPrefix("http")
            ? URL(string: value)
            : URL(string: "https://smotret-anime.com")?.appendingPathComponent(value)
    else { return nil }
    guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
      return base
    }
    if let token = try await client.accessToken(), !token.isEmpty {
      components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: "access_token", value: token)]
    }
    return components.url
  }

  // MARK: - Tolerant embed decoding

  /// The embed payload is an opaque object; extract URL lists from the common shapes:
  /// `{ video: { urlList: [...] } }`, `{ urlList: [...] }`, `{ videos: [{ urlList: [...] }] }`
  /// (older/assumed), and the live shape `{ stream: [{ height, urls: [...] }], download: [{ height, url }] }`.
  static func files(from payload: GenericData) -> [PlaybackFile] {
    let urlLists: [[String]] = payload.stringList(
      keyPaths: ["video.urlList", "urlList", "videos.urlList", "stream.urls", "download.url"])
    let urls = urlLists.flatMap { $0 }
    // The live `stream` list is quality-ordered (height); dedupe + keep the first URL per entry.
    return urls.enumerated().map { index, url in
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
