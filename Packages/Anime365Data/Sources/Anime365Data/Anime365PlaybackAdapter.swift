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
    guard let episodeID = episode?.integerValue else {
      throw MediaError.unavailable(contentID)
    }
    do {
      let files = try await resolveFiles(
        episodeID: episodeID, contentID: contentID, translation: translation)
      guard let first = files.first, let url = URL(string: first.httpURL) else {
        throw MediaError.unavailable(contentID)
      }
      return PlaybackSource(url: url, isRemote: true)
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

  /// Resolves the rendition list from a translation's embed payload. When no translation is
  /// chosen, the first active translation for the series is used (a translation picker is a
  /// player-level concern). `/videos/{id}` is not used for playback — its urlList carries
  /// torrent magnets, not streams.
  private func resolveFiles(
    episodeID: Int,
    contentID: ContentID,
    translation: TranslationID?
  ) async throws -> [PlaybackFile] {
    let translationID: Int
    if let chosen = translation?.integerValue {
      translationID = chosen
    } else if let seriesID = contentID.integerValue {
      let translations = try await client.performRequest(
        with: TranslationsListRequest(seriesId: seriesID),
        decodingType: ListEnvelope<Translation>.self).data
      // Prefer a Russian voiceover; fall back to any active translation (a translation picker is
      // a player-level concern).
      let active = translations.filter { $0.isActive == 1 }
      let defaultID = active.first { $0.type == "voiceRu" && $0.typeLang == "ru" }?.id
        ?? active.first?.id
      guard let defaultID else {
        throw MediaError.unavailable(contentID)
      }
      translationID = defaultID
    } else {
      throw MediaError.unavailable(contentID)
    }
    let embed = try await client.performRequest(
      with: TranslationEmbedRequest(id: translationID),
      decodingType: Envelope<GenericData>.self).data
    return Anime365PlaybackAdapter.files(from: embed)
  }

  // MARK: - Tolerant embed decoding

  /// The embed payload is an opaque object; extract URL lists from the common shapes:
  /// `{ video: { urlList: [...] } }`, `{ urlList: [...] }`, `{ videos: [{ urlList: [...] }] }`.
  static func files(from payload: GenericData) -> [PlaybackFile] {
    let urlLists: [[String]] = payload.stringList(keyPaths: ["video.urlList", "urlList", "videos.urlList"])
    let urls = urlLists.flatMap { $0 }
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

  /// Extracts string arrays along dotted key paths (e.g. "video.urlList").
  func stringList(keyPaths: [String]) -> [[String]] {
    keyPaths.compactMap { keyPath in
      let keys = keyPath.split(separator: ".")
      guard let node = keys.first, let value = storage[String(node)] else { return nil }
      let rest = keys.dropFirst()
      let final = rest.reduce(value) { partial, key in
        guard case .object(let dict) = partial else { return partial }
        return dict[String(key)] ?? partial
      }
      guard case .array(let items) = final else { return nil }
      return items.compactMap { item in
        guard case .string(let string) = item else { return nil }
        return string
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
