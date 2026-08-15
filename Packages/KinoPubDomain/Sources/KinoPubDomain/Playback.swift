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

/// One playable rendition with its concrete stream URLs.
public struct PlaybackFile: Equatable, Hashable, Sendable {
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
