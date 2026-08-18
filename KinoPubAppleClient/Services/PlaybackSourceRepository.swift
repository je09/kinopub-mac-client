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
  /// External (non-embedded) subtitle files for this media, with freshly signed URLs.
  func subtitles(mediaID: Int) async throws -> [PlaybackSubtitleTrack]
  /// The bytes of one of those subtitle files. Fetching them is the provider's business: kino.pub
  /// links are self-signed CDN URLs, Anime365's need the provider session.
  func subtitleData(at url: URL) async throws -> Data
  func signedURL(file: String, type: String) async throws -> URL
  /// Whether a failed stream can be recovered by re-resolving the source. Provider-specific policy:
  /// kino.pub refreshes expired signed URLs; other providers may have no recovery at all.
  func canRecover(after kind: PlaybackFailureKind) -> Bool
  /// Human-readable text for a refused stream. HTTP codes are provider-specific (kino.pub: 403
  /// is a rate limit, not a generic refusal), so each provider words its own failures. Default:
  /// the shared provider-neutral mapping.
  func failureMessage(nsError: NSError?, statusCode: Int?) -> String
}

nonisolated extension PlaybackSourceRemote {
  func failureMessage(nsError: NSError?, statusCode: Int?) -> String {
    PlaybackFailureMessage.text(nsError: nsError, statusCode: statusCode)
  }
}

nonisolated struct VideoContentPlaybackSourceRemote: PlaybackSourceRemote {
  let contentService: any VideoContentService

  func files(mediaID: Int) async throws -> [PlaybackFile] {
    try await contentService.fetchMediaLinks(mediaID: mediaID).files.map(PlayableItemMapping.mapFile)
  }

  func subtitles(mediaID: Int) async throws -> [PlaybackSubtitleTrack] {
    (try await contentService.fetchMediaLinks(mediaID: mediaID).subtitles ?? [])
      .compactMap(PlayableItemMapping.mapSubtitle)
  }

  /// The subtitle link carries its own token, so this is a plain download — no API session.
  func subtitleData(at url: URL) async throws -> Data {
    let (data, response) = try await URLSession.shared.data(from: url)
    // An expired link answers with an error page, not an error: treat any non-2xx as no subtitles
    // rather than feeding HTML to the cue parser.
    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
      throw PlaybackSourceError.unavailable
    }
    return data
  }

  /// kino.pub signals rate limiting with 403 (not 429), so a refused stream carries the
  /// rate-limit wording; everything else uses the shared mapping.
  nonisolated func failureMessage(nsError: NSError?, statusCode: Int?) -> String {
    if statusCode == 403 || nsError?.code == NSURLErrorNoPermissionsToReadFile {
      return NSLocalizedString("KinoPub has received too many requests. Wait a minute, then try again.", comment: "Playback failure")
    }
    return PlaybackFailureMessage.text(nsError: nsError, statusCode: statusCode)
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
      let fresh = await freshURL(for: progressiveFile(in: descriptor.files), type: .http) ?? url
      return .remote(RemotePlaybackSource(url: fresh, recovery: .http, subtitleURL: nil, audioLanguage: nil))
    }

    if let file = usableHLSFile(in: descriptor.files),
       let value = file.hls4URL,
       let url = URL(string: value)
    {
      let fresh = await freshURL(for: file, type: .hls4) ?? url
      return .remote(RemotePlaybackSource(url: fresh, recovery: .hls4, subtitleURL: nil, audioLanguage: nil))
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

  /// The item's external subtitle files (kino.pub ships them next to the stream, one per language).
  /// Empty for providers that resolve playback themselves — those carry their subtitle in the
  /// resolved source. Failures are not surfaced: no list simply means no subtitle menu entries.
  func externalSubtitles(for descriptor: PlaybackSourceDescriptor) async -> [PlaybackSubtitleTrack] {
    guard !descriptor.files.isEmpty else { return [] }
    return (try? await remote.subtitles(mediaID: descriptor.mediaID)) ?? []
  }

  /// Downloads one external subtitle file. The URL is re-resolved from the media first: the listed
  /// link is signed and short-lived, so a track chosen well into playback would otherwise 403.
  func externalSubtitleData(
    for track: PlaybackSubtitleTrack,
    in descriptor: PlaybackSourceDescriptor
  ) async -> Data? {
    let refreshed = (try? await remote.subtitles(mediaID: descriptor.mediaID))?
      .first { $0.id == track.id }
    return try? await remote.subtitleData(at: (refreshed ?? track).url)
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

  /// Provider-scoped failure wording: Anime365-style items resolve through the playback repository,
  /// everything else through the remote source contract.
  func failureMessage(nsError: NSError?, statusCode: Int?) -> String {
    if let playbackRepository {
      return playbackRepository.failureMessage(nsError: nsError, statusCode: statusCode)
    }
    return remote.failureMessage(nsError: nsError, statusCode: statusCode)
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

  /// Mints a fresh signed URL for a file whose metadata URL may already have expired.
  ///
  /// kino.pub bakes a *signed, short-lived* URL into item metadata. That metadata is fetched while
  /// browsing and can be minutes old by the time the user presses play, so the CDN answers the very
  /// first request with 403 and playback only survives on the recovery path. Minting up front from
  /// the file's stable path removes that race; a failure here is not fatal, the caller falls back
  /// to the embedded URL.
  private func freshURL(for file: PlaybackFile?, type: PlaybackRecoverySource) async -> URL? {
    guard let path = file?.filePath, !path.isEmpty else { return nil }
    return try? await remote.signedURL(file: path, type: type.rawValue)
  }

  nonisolated private func usableHLSFile(in files: [PlaybackFile]) -> PlaybackFile? {
    files.first { file in
      guard let value = file.hls4URL, !value.isEmpty, URL(string: value) != nil else { return false }
      return true
    }
  }

  nonisolated private func hasUsableHLS(in files: [PlaybackFile]) -> Bool {
    usableHLSFile(in: files) != nil
  }

  nonisolated private func progressiveURL(in files: [PlaybackFile]) -> URL? {
    let value = BestVideoQualityFinder.bestProgressiveURL(for: files)
    return value.isEmpty ? nil : URL(string: value)
  }

  /// The file backing `progressiveURL`, so a fresh URL is minted for the same rendition.
  nonisolated private func progressiveFile(in files: [PlaybackFile]) -> PlaybackFile? {
    let value = BestVideoQualityFinder.bestProgressiveURL(for: files)
    return files.first { $0.httpURL == value }
  }

  nonisolated private func preferredFile(in files: [PlaybackFile], maximumResolution: Int?) -> PlaybackFile? {
    let eligible = maximumResolution.map { limit in
      files.filter { $0.height <= limit }
    } ?? files
    let candidates = eligible.isEmpty ? files : eligible
    return candidates.max { $0.height < $1.height }
  }
}
