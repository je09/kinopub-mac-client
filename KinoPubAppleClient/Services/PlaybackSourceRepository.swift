import Foundation
@preconcurrency import KinoPubKit
import KinoPubData
import KinoPubDomain
import KinoPubLogging
import OSLog

nonisolated struct PlaybackSourceDescriptor: Sendable {
  /// Provider-qualified identity of the playable item (series for episodes, title for movies).
  /// Optional only for legacy transport items that cannot be mapped; kino.pub always provides one.
  let contentID: ContentID?
  /// Transport media id used to mint fresh playback files (kino.pub media-links).
  let mediaID: Int
  /// The episode being played (nil for whole-item playables); needed by provider playback resolvers.
  let episodeID: EpisodeID?
  let files: [PlaybackFile]
  let trailerURL: String?
  let isThreeDimensional: Bool
}

nonisolated struct RemotePlaybackSource: Equatable, Sendable {
  let url: URL
  let recovery: PlaybackRecoverySource
  let subtitleURL: URL?
  let audioLanguage: String?
}

nonisolated enum ResolvedPlaybackSource: Equatable, Sendable {
  case local(URL)
  case remote(RemotePlaybackSource)
  case trailer(URL)

  var url: URL {
    switch self {
    case .local(let url): return url
    case .remote(let source): return source.url
    case .trailer(let url): return url
    }
  }

  var subtitleURL: URL? {
    if case .remote(let source) = self { return source.subtitleURL }
    return nil
  }

  var audioLanguage: String? {
    if case .remote(let source) = self { return source.audioLanguage }
    return nil
  }

  var isRemoteMedia: Bool {
    if case .remote = self { return true }
    return false
  }
}

nonisolated enum PlaybackSourceError: LocalizedError, Sendable {
  case unavailable
  case missingFilePath
  case invalidURL

  var errorDescription: String? {
    switch self {
    case .unavailable: return "No playable source is available."
    case .missingFilePath: return "The media file does not include a path."
    case .invalidURL: return "The playback service returned an invalid URL."
    }
  }
}

nonisolated protocol PlaybackSourceRemote: Sendable {
  func files(mediaID: Int) async throws -> [PlaybackFile]
  func signedURL(file: String, type: String) async throws -> URL
  /// Whether a failed stream can be recovered by re-resolving the source. Provider-specific policy:
  /// kino.pub refreshes expired signed URLs; other providers may have no recovery at all.
  func canRecover(after kind: PlaybackFailureKind) -> Bool
}

nonisolated struct VideoContentPlaybackSourceRemote: PlaybackSourceRemote {
  let contentService: any VideoContentService

  func files(mediaID: Int) async throws -> [PlaybackFile] {
    try await contentService.fetchMediaLinks(mediaID: mediaID).files.map(PlayableItemMapping.mapFile)
  }

  /// kino.pub signed media URLs expire; a refused stream is recovered by minting a fresh URL.
  func canRecover(after kind: PlaybackFailureKind) -> Bool {
    kind == .forbidden
  }

  func signedURL(file: String, type: String) async throws -> URL {
    let value = try await contentService.fetchMediaVideoLink(file: file, type: type).url
    guard let url = URL(string: value), !value.isEmpty else { throw PlaybackSourceError.invalidURL }
    return url
  }
}

actor PlaybackSourceRepository {
  private let downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>
  private let remote: any PlaybackSourceRemote
  private let fileMetadata: any FileMetadataReading
  /// Optional provider playback resolver for items without inline files (e.g. Anime365 episodes
  /// and movies resolve through the provider's /videos|embed endpoint at play time).
  private let playbackRepository: (any PlaybackRepository)?
  /// Provider-qualified refreshed-file cache: equal numeric ids from different providers never collide.
  private var refreshedFiles: [ContentID: [PlaybackFile]] = [:]
  private let subtitleMaterializer: any SubtitleFileMaterializing

  init(
    downloadedFilesDatabase: DownloadedFilesDatabase<DownloadMeta>,
    remote: any PlaybackSourceRemote,
    fileMetadata: any FileMetadataReading,
    playbackRepository: (any PlaybackRepository)? = nil,
    subtitleMaterializer: any SubtitleFileMaterializing = NoopSubtitleFileMaterializer()
  ) {
    self.downloadedFilesDatabase = downloadedFilesDatabase
    self.remote = remote
    self.fileMetadata = fileMetadata
    self.playbackRepository = playbackRepository
    self.subtitleMaterializer = subtitleMaterializer
  }

  func resolveInitialSource(
    for descriptor: PlaybackSourceDescriptor,
    mode: WatchMode,
    translation: TranslationID? = nil
  ) async throws -> ResolvedPlaybackSource {
    if mode == .trailer {
      guard let value = descriptor.trailerURL,
            let url = URL(string: value),
            !value.isEmpty
      else { throw PlaybackSourceError.unavailable }
      return .trailer(url)
    }

    if let localURL = localURL(for: descriptor) {
      return .local(localURL)
    }

    // Progressive (http) rendition: 3D always, and as a fallback when no HLS track is usable.
    if let url = progressiveURL(in: descriptor.files), (descriptor.isThreeDimensional || !hasUsableHLS(in: descriptor.files)) {
      return .remote(RemotePlaybackSource(url: url, recovery: .http, subtitleURL: nil, audioLanguage: nil))
    }

    if let value = usableHLSURL(in: descriptor.files),
       let url = URL(string: value)
    {
      return .remote(RemotePlaybackSource(url: url, recovery: .hls4, subtitleURL: nil, audioLanguage: nil))
    }

    // No inline files: the provider's own playback resolver mints the URL (providers without
    // inline files resolve at play time; the adapter gates the provider itself).
    if let playbackRepository, let contentID = descriptor.contentID {
      let source = try await playbackRepository.playbackSource(
        for: contentID,
        episode: descriptor.episodeID,
        translation: translation)
      // Subtitles are materialized off the critical path so a slow subtitle fetch never delays
      // playback start (see `materializeSubtitle`).
      return .remote(RemotePlaybackSource(
        url: source.url,
        recovery: .hls4,
        subtitleURL: source.subtitleURL,
        audioLanguage: source.audioLanguage))
    }

    throw PlaybackSourceError.unavailable
  }

  func refreshedSource(
    for descriptor: PlaybackSourceDescriptor,
    source: PlaybackRecoverySource,
    maximumResolution: Int?
  ) async throws -> ResolvedPlaybackSource {
    let files: [PlaybackFile]
    if let contentID = descriptor.contentID,
       let cached = refreshedFiles[contentID] {
      files = cached
    } else {
      let loadedFiles = try await remote.files(mediaID: descriptor.mediaID)
      guard !loadedFiles.isEmpty else { throw PlaybackSourceError.unavailable }
      if let contentID = descriptor.contentID {
        refreshedFiles[contentID] = loadedFiles
      }
      files = loadedFiles
    }

    guard let file = preferredFile(in: files, maximumResolution: maximumResolution),
          let path = file.filePath,
          !path.isEmpty
    else { throw PlaybackSourceError.missingFilePath }

    let url = try await remote.signedURL(file: path, type: source.rawValue)
    return .remote(RemotePlaybackSource(url: url, recovery: source, subtitleURL: nil, audioLanguage: nil))
  }

  /// The provider's selectable translations for the current episode (empty for single-source
  /// providers). Passing the episode keeps the picker on the playing rendition's episode.
  func availableTranslations(
    for contentID: ContentID,
    episode: EpisodeID?
  ) async -> [ProviderTranslationOption] {
    guard let playbackRepository else { return [] }
    return (try? await playbackRepository.availableTranslations(for: contentID, episode: episode)) ?? []
  }

  /// Fetches the provider's subtitle file and writes it to a local temp file. Called off the
  /// playback critical path; a failure simply leaves subtitles absent.
  func materializeSubtitle(for remoteURL: URL?) async -> URL? {
    guard let remoteURL, let playbackRepository else {
      Logger.app.debug("subtitle: no remote url or repository")
      return nil
    }
    guard let data = try? await playbackRepository.subtitleData(for: remoteURL), !data.isEmpty else {
      Logger.app.debug("subtitle: fetch returned no data for \(remoteURL.absoluteString.prefix(60))")
      return nil
    }
    Logger.app.debug("subtitle: fetched \(data.count) bytes, head \(String(data: data.prefix(12), encoding: .utf8) ?? "?")")
    return subtitleMaterializer.materialize(data, remoteURL: remoteURL)
  }

  func sourceStillExists(_ source: ResolvedPlaybackSource) -> Bool {
    guard case .local(let url) = source else { return true }
    return fileMetadata.fileExists(at: url)
  }

  /// Provider-scoped recovery policy: ask the playback adapter whether this failure is recoverable.
  func canRecover(after kind: PlaybackFailureKind) -> Bool {
    remote.canRecover(after: kind)
  }

  private func localURL(for descriptor: PlaybackSourceDescriptor) -> URL? {
    // Transitional numeric matching: the downloaded-files database is still keyed by transport ids.
    // Provider-qualified content is matched through its numeric kino.pub component when available.
    let numericIDs = Set(
      [descriptor.contentID?.integerValue, descriptor.mediaID].compactMap { $0 })
    let matches = (downloadedFilesDatabase.readData() ?? []).filter {
      numericIDs.contains($0.metadata.id)
    }
    let sourceURLs = Set(descriptor.files.map(\.httpURL))
    let match = matches.first(where: { sourceURLs.contains($0.originalURL.absoluteString) })
      ?? matches.first
    guard let match else { return nil }
    let url = downloadedFilesDatabase.localFileURL(for: match)
    return fileMetadata.fileExists(at: url) ? url : nil
  }

  nonisolated private func usableHLSURL(in files: [PlaybackFile]) -> String? {
    files.first { file in
      guard let value = file.hls4URL, !value.isEmpty, URL(string: value) != nil else { return false }
      return true
    }?.hls4URL
  }

  nonisolated private func hasUsableHLS(in files: [PlaybackFile]) -> Bool {
    usableHLSURL(in: files) != nil
  }

  nonisolated private func progressiveURL(in files: [PlaybackFile]) -> URL? {
    let value = BestVideoQualityFinder.bestProgressiveURL(for: files)
    return value.isEmpty ? nil : URL(string: value)
  }

  nonisolated private func preferredFile(in files: [PlaybackFile], maximumResolution: Int?) -> PlaybackFile? {
    let eligible = maximumResolution.map { limit in
      files.filter { $0.height <= limit }
    } ?? files
    let candidates = eligible.isEmpty ? files : eligible
    return candidates.max { $0.height < $1.height }
  }
}
