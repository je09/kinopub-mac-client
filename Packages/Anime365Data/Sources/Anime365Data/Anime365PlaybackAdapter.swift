import Foundation
import Anime365Backend
import KinoPubDomain

/// Anime365 playback: `/videos/{id}` maps the rendition URL list to a remote `PlaybackSource`.
///
/// The translation-embed flow (`/translations/embed/{id}`) returns an opaque payload; resolution
/// through a chosen translation is added once the payload shape is verified against the live API.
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
      let video = try await client.performRequest(
        with: VideoDetailRequest(id: episodeID),
        decodingType: Envelope<Video>.self).data
      let files = Anime365Mapper.playbackFiles(from: video)
      guard let first = files.first, let url = URL(string: first.httpURL) else {
        throw MediaError.unavailable(contentID)
      }
      return PlaybackSource(url: url, isRemote: true)
    } catch is CancellationError {
      throw MediaError.transport(.cancelled)
    } catch let error as APIError {
      throw MediaError.transport(Anime365CatalogAdapter.transportError(error))
    } catch {
      throw MediaError.transport(.unknown)
    }
  }
}
