//
//  DownloadMeta.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 10.11.2023.
//

import Foundation
import KinoPubDomain
import KinoPubKit

nonisolated public struct DownloadMeta: Codable, Equatable, Sendable {
  public var id: Int
  /// Playable renditions (domain). Codable with the transport file shape so legacy entries decode.
  public var files: [PlaybackFile]
  public var originalTitle: String
  public var localizedTitle: String
  public var imageUrl: String
  /// kino.pub transport media id (the series/movie id) — watch-sync and download-status key.
  public var mediaID: Int
  public var video: Int?
  public var season: Int?
  /// The quality the user chose to download (e.g. "1080p"). Optional so older saved entries decode.
  public var quality: String?
  /// The episode marker for series (e.g. "S4E4"); nil for movies. Kept separate from the titles so
  /// it isn't repeated on both the localized and original title lines.
  public var episode: String?

  /// Persisted shape keeps the legacy nested `metadata: {id, video, season}` object, so databases
  /// written before the flattening decode unchanged (and re-encode identically).
  private enum CodingKeys: String, CodingKey {
    case id, files, originalTitle, localizedTitle, imageUrl, metadata, quality, episode
  }

  public init(
    id: Int,
    files: [PlaybackFile],
    originalTitle: String,
    localizedTitle: String,
    imageUrl: String,
    mediaID: Int,
    video: Int?,
    season: Int?,
    quality: String?,
    episode: String?
  ) {
    self.id = id
    self.files = files
    self.originalTitle = originalTitle
    self.localizedTitle = localizedTitle
    self.imageUrl = imageUrl
    self.mediaID = mediaID
    self.video = video
    self.season = season
    self.quality = quality
    self.episode = episode
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(Int.self, forKey: .id)
    files = try container.decode([PlaybackFile].self, forKey: .files)
    originalTitle = try container.decode(String.self, forKey: .originalTitle)
    localizedTitle = try container.decode(String.self, forKey: .localizedTitle)
    imageUrl = try container.decode(String.self, forKey: .imageUrl)
    if let meta = try container.decodeIfPresent(LegacyMetadata.self, forKey: .metadata) {
      mediaID = meta.id
      video = meta.video
      season = meta.season
    } else {
      mediaID = 0
      video = nil
      season = nil
    }
    quality = try container.decodeIfPresent(String.self, forKey: .quality)
    episode = try container.decodeIfPresent(String.self, forKey: .episode)
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(files, forKey: .files)
    try container.encode(originalTitle, forKey: .originalTitle)
    try container.encode(localizedTitle, forKey: .localizedTitle)
    try container.encode(imageUrl, forKey: .imageUrl)
    try container.encode(LegacyMetadata(id: mediaID, video: video, season: season), forKey: .metadata)
    try container.encodeIfPresent(quality, forKey: .quality)
    try container.encodeIfPresent(episode, forKey: .episode)
  }

  /// Legacy nested `metadata` payload (identical JSON shape to `WatchingMetadata`).
  private struct LegacyMetadata: Codable {
    let id: Int
    let video: Int?
    let season: Int?
  }
}

nonisolated extension DownloadMeta: DownloadFileNaming {
  /// Human-readable base filename for the saved file, e.g. "Бесстыжие S10E1 (480p)".
  public var downloadFileBaseName: String? {
    var name = localizedTitle
    if let episode, !episode.isEmpty { name += " \(episode)" }
    if let quality, !quality.isEmpty { name += " (\(quality))" }
    // Strip characters that are illegal / awkward in a filename.
    let cleaned =
    name
      .components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>"))
      .joined(separator: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return cleaned.isEmpty ? nil : cleaned
  }
}

nonisolated extension DownloadMeta {
  /// Human-readable label for download notifications, e.g. "S1E3 · Title" or just "Title".
  var notificationTitle: String {
    [episode, localizedTitle]
      .compactMap { $0 }
      .filter { !$0.isEmpty }
      .joined(separator: " · ")
  }
  
  static func make(
    id: Int,
    files: [PlaybackFile],
    originalTitle: String,
    localizedTitle: String,
    imageUrl: String,
    mediaID: Int,
    video: Int?,
    season: Int?,
    name: String,
    isSeries: Bool,
    quality: String? = nil
  ) -> DownloadMeta {
    DownloadMeta(
      id: id,
      files: files,
      originalTitle: originalTitle,
      localizedTitle: localizedTitle,
      imageUrl: imageUrl,
      mediaID: mediaID,
      video: video,
      season: season,
      quality: quality,
      episode: isSeries ? name : nil)
  }
}

nonisolated extension DownloadMeta {
  /// Provider-neutral player input for a downloaded item (the player resolves the local file).
  var playbackItem: PlaybackItem {
    let contentID = LegacyMediaIdentity.contentIDOrFallback(for: id)
    return PlaybackItem(
      contentID: contentID,
      transportID: mediaID,
      episodeID: nil,
      episodeNumber: video,
      seasonNumber: season,
      title: localizedTitle,
      subtitle: originalTitle,
      files: files,
      trailerURL: nil,
      isThreeDimensional: false)
  }
}
