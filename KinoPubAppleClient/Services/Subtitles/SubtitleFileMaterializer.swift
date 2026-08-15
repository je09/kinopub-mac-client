//
//  SubtitleFileMaterializer.swift
//  KinoPubAppleClient
//
//  Writes fetched subtitle bytes to a local temp file so AVPlayer can read them (AVFoundation
//  cannot send the app's session cookies to the provider CDN). Filesystem access lives here, in
//  the service layer; the player repository only sees the protocol.
//

import Foundation

/// Writes subtitle data to a local file the player can load.
nonisolated protocol SubtitleFileMaterializing: Sendable {
  func materialize(_ data: Data, remoteURL: URL) -> URL?
}

/// No-op materializer for previews and tests that never resolve subtitles.
nonisolated struct NoopSubtitleFileMaterializer: SubtitleFileMaterializing {
  func materialize(_ data: Data, remoteURL: URL) -> URL? { nil }
}

nonisolated struct SystemSubtitleFileMaterializer: SubtitleFileMaterializing {
  func materialize(_ data: Data, remoteURL: URL) -> URL? {
    guard !data.isEmpty else { return nil }
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("subtitles", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let localURL = directory
      .appendingPathComponent("\(remoteURL.lastPathComponent).vtt")
    guard (try? data.write(to: localURL)) != nil else { return nil }
    return localURL
  }
}
