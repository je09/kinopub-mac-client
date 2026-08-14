import Foundation
import KinoPubBackend
import KinoPubDomain

/// kino.pub adapter for the provider-neutral playback capability. Resolves a fresh media-links
/// response and selects the best progressive/HLS URL, mirroring the player's existing preference.
public struct PlaybackRepositoryAdapter: PlaybackRepository {
  private let client: any HTTPClient

  public init(client: any HTTPClient) {
    self.client = client
  }

  public func playbackSource(
    for contentID: ContentID,
    episode: EpisodeID?,
    translation: TranslationID?
  ) async throws -> PlaybackSource {
    guard contentID.provider == .kinoPub, let numericID = contentID.integerValue else {
      throw MediaError.invalidContent(contentID)
    }
    guard translation == nil || translation?.provider == .kinoPub else {
      throw MediaError.invalidContent(contentID)
    }
    // kino.pub media-links addresses a movie video or episode by its own numeric id.
    let mediaID = episode?.integerValue ?? numericID
    do {
      let links = try await client.performRequest(
        with: MediaLinksRequest(mediaID: mediaID),
        decodingType: MediaLinksData.self,
        forceRefresh: true
      )
      guard !links.files.isEmpty,
            let url = Self.bestURL(in: links.files)
      else { throw MediaError.unavailable(contentID) }
      return PlaybackSource(url: url, isRemote: true)
    } catch let error as MediaError {
      throw error
    } catch is CancellationError {
      throw MediaError.transport(.cancelled)
    } catch {
      throw MediaError.transport(.unknown)
    }
  }

  private static func bestURL(in files: [FileInfo]) -> URL? {
    for file in files {
      let value = file.url.hls4
      if !value.isEmpty, let url = URL(string: value) {
        return url
      }
    }
    for file in files {
      let value = file.url.http
      if !value.isEmpty, let url = URL(string: value) {
        return url
      }
    }
    return nil
  }
}
