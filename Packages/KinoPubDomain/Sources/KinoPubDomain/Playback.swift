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
