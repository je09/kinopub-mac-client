import KinoPubBackend
import KinoPubDomain

/// Temporary mapping boundary for legacy kino.pub DTOs that still expose numeric identifiers.
/// Provider-neutral presentation code consumes only the resulting `ContentID`.
nonisolated enum LegacyMediaIdentity {
  static func contentID(for numericID: Int) -> ContentID? {
    ContentID(provider: .kinoPub, integerValue: numericID)
  }

  static func episodeID(for numericID: Int) -> EpisodeID {
    EpisodeID(provider: .kinoPub, integerValue: numericID)
      ?? EpisodeID(uncheckedProvider: .kinoPub, rawValue: "\(numericID)")
  }
}

nonisolated extension MediaItem {
  var contentID: ContentID? {
    LegacyMediaIdentity.contentID(for: id)
  }
}

nonisolated extension DownloadMeta {
  var contentID: ContentID? {
    LegacyMediaIdentity.contentID(for: id)
  }
}

nonisolated extension WatchingMetadata {
  var contentID: ContentID? {
    LegacyMediaIdentity.contentID(for: id)
  }
}
