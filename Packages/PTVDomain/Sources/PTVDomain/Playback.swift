import Foundation

/// Provider-neutral resume point owned by the local library.
public struct PlaybackRecord: Equatable, Codable, Sendable {
  public let contentID: ContentID
  public let episodeID: EpisodeID?
  public let translationID: TranslationID?
  public let position: TimeInterval
  public let duration: TimeInterval
  public let updatedAt: Date

  public init?(
    contentID: ContentID,
    episodeID: EpisodeID? = nil,
    translationID: TranslationID? = nil,
    position: TimeInterval,
    duration: TimeInterval,
    updatedAt: Date
  ) {
    guard position.isFinite,
          duration.isFinite,
          position >= 0,
          duration > 0,
          position <= duration
    else { return nil }

    if let episodeID, episodeID.provider != contentID.provider { return nil }
    if let translationID, translationID.provider != contentID.provider { return nil }

    self.contentID = contentID
    self.episodeID = episodeID
    self.translationID = translationID
    self.position = position
    self.duration = duration
    self.updatedAt = updatedAt
  }

  private enum CodingKeys: String, CodingKey {
    case contentID
    case episodeID
    case translationID
    case position
    case duration
    case updatedAt
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let contentID = try container.decode(ContentID.self, forKey: .contentID)
    let episodeID = try container.decodeIfPresent(EpisodeID.self, forKey: .episodeID)
    let translationID = try container.decodeIfPresent(TranslationID.self, forKey: .translationID)
    let position = try container.decode(TimeInterval.self, forKey: .position)
    let duration = try container.decode(TimeInterval.self, forKey: .duration)
    let updatedAt = try container.decode(Date.self, forKey: .updatedAt)

    guard let value = Self(
      contentID: contentID,
      episodeID: episodeID,
      translationID: translationID,
      position: position,
      duration: duration,
      updatedAt: updatedAt
    ) else {
      throw DecodingError.dataCorruptedError(
        forKey: .contentID,
        in: container,
        debugDescription: "Playback record contains invalid progress or mixed providers."
      )
    }
    self = value
  }
}

// MARK: - Player input

/// One external subtitle file offered by a provider (kino.pub ships .srt files alongside the
/// stream; Anime365 a .vtt). The player fetches and renders these itself — AVFoundation cannot
/// sideload a text track into a remote HLS asset.
public struct PlaybackSubtitleTrack: Equatable, Hashable, Sendable, Identifiable {
  /// Stable within one media item: the language plus the file path, so a re-fetch (fresh signed
  /// URLs, same files) keeps the user's selection pointing at the same track.
  public let id: String
  /// ISO-ish language code as the provider reports it ("rus", "eng"), possibly empty.
  public let language: String
  public let url: URL
  /// Forced tracks only caption foreign-language lines, so they are labelled apart.
  public let isForced: Bool
  /// Provider-declared timing offset in seconds, applied to every cue.
  public let shift: TimeInterval

  public init(id: String, language: String, url: URL, isForced: Bool = false, shift: TimeInterval = 0) {
    self.id = id
    self.language = language
    self.url = url
    self.isForced = isForced
    self.shift = shift
  }
}


/// One playable rendition with its concrete stream URLs. Codable with the kino.pub transport
/// shape (`w`/`h`/`quality`/`quality_id`/`file`/`url{http,hls,hls4,hls2}`) so persisted download
/// records written by the old `FileInfo`-based model decode unchanged.
public struct PlaybackFile: Equatable, Hashable, Codable, Sendable {
  public let quality: String
  public let qualityID: Int
  public let width: Int
  public let height: Int
  /// Stable server-side media path used to mint a fresh signed URL.
  public let filePath: String?
  public let httpURL: String
  public let hls4URL: String?

  public init(
    quality: String,
    qualityID: Int,
    width: Int,
    height: Int,
    filePath: String?,
    httpURL: String,
    hls4URL: String?
  ) {
    self.quality = quality
    self.qualityID = qualityID
    self.width = width
    self.height = height
    self.filePath = filePath
    self.httpURL = httpURL
    self.hls4URL = hls4URL
  }

  private enum CodingKeys: String, CodingKey {
    case quality
    case qualityID = "quality_id"
    case width = "w"
    case height = "h"
    case filePath = "file"
    case httpURL = "http_url"
    case hls4URL = "hls4_url"
  }

  public init(from decoder: any Decoder) throws {
    // kino.pub transport shape: url is a nested {http,hls,hls4,hls2} object, w/h are the dimensions.
    let container = try decoder.container(keyedBy: NestedCodingKeys.self)
    quality = try container.decodeIfPresent(String.self, forKey: .quality) ?? ""
    qualityID = try container.decodeIfPresent(Int.self, forKey: .qualityID) ?? 0
    width = try container.decodeIfPresent(Int.self, forKey: .width) ?? 0
    height = try container.decodeIfPresent(Int.self, forKey: .height) ?? 0
    filePath = try container.decodeIfPresent(String.self, forKey: .filePath)
    let url = try container.decodeIfPresent(URLContainer.self, forKey: .url) ?? URLContainer()
    httpURL = url.http
    hls4URL = url.hls4.isEmpty ? nil : url.hls4
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: NestedCodingKeys.self)
    try container.encode(quality, forKey: .quality)
    try container.encode(qualityID, forKey: .qualityID)
    try container.encode(width, forKey: .width)
    try container.encode(height, forKey: .height)
    try container.encodeIfPresent(filePath, forKey: .filePath)
    var url = container.nestedContainer(keyedBy: URLKeys.self, forKey: .url)
    try url.encode(httpURL, forKey: .http)
    try url.encode(hls4URL ?? "", forKey: .hls4)
    try url.encode("", forKey: .hls)
    try url.encode("", forKey: .hls2)
  }

  private enum NestedCodingKeys: String, CodingKey {
    case quality
    case qualityID = "quality_id"
    case width = "w"
    case height = "h"
    case filePath = "file"
    case url
  }

  private enum URLKeys: String, CodingKey {
    case http, hls, hls4, hls2
  }

  private struct URLContainer: Decodable {
    var http = ""
    var hls4 = ""
    init() {}
    init(from decoder: any Decoder) throws {
      let container = try decoder.container(keyedBy: URLKeys.self)
      http = try container.decodeIfPresent(String.self, forKey: .http) ?? ""
      hls4 = try container.decodeIfPresent(String.self, forKey: .hls4) ?? ""
    }
  }
}

/// Provider-neutral input for the player: one item (movie or episode) with its rendition list.
/// The queue-adjacent episode navigation uses `episodeID`; movies leave it nil.
public struct PlaybackItem: Equatable, Hashable, Identifiable, Sendable {
  public let contentID: ContentID
  /// Provider-scoped transport id used to refresh signed URLs (kino.pub: the numeric media id).
  public let transportID: Int
  /// The episode this item represents, when the playable is a series episode.
  public let episodeID: EpisodeID?
  /// Episode number within its season (watch-sync key), nil for whole-item playables.
  public let episodeNumber: Int?
  /// Season number (watch-sync key), nil for whole-item playables.
  public let seasonNumber: Int?
  public let title: String
  public let subtitle: String?
  public let files: [PlaybackFile]
  public let trailerURL: String?
  public let isThreeDimensional: Bool

  public init(
    contentID: ContentID,
    transportID: Int,
    episodeID: EpisodeID?,
    episodeNumber: Int?,
    seasonNumber: Int?,
    title: String,
    subtitle: String?,
    files: [PlaybackFile],
    trailerURL: String?,
    isThreeDimensional: Bool
  ) {
    self.contentID = contentID
    self.transportID = transportID
    self.episodeID = episodeID
    self.episodeNumber = episodeNumber
    self.seasonNumber = seasonNumber
    self.title = title
    self.subtitle = subtitle
    self.files = files
    self.trailerURL = trailerURL
    self.isThreeDimensional = isThreeDimensional
  }

  /// Identity for queue navigation: episode id when present, else the content id.
  public var navigationID: String {
    episodeID?.rawValue ?? contentID.rawValue
  }

  /// `Identifiable` surface (queue navigation uses `navigationID`).
  public var id: String { navigationID }
}
