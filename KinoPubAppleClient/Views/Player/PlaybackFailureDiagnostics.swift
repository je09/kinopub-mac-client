//
//  PlaybackFailureDiagnostics.swift
//  KinoPubAppleClient
//
//  Failure classification for AVPlayerItem errors, consumed by `PlayerManager` when deciding whether
//  a failed remote stream is a forbidden (expired signed URL) playback that can be recovered by
//  refreshing the source, versus a terminal failure to surface to the user.
//
//  The 403 status only exists on the AVFoundation error log, so the classification reads it at the
//  player boundary — the recovery *decision* lives in `PlayerManager`, and the wordings come from
//  each provider's logic layer (`PlaybackSourceRepository.failureMessage`).
//

import AVFoundation
import Foundation
import KinoPubDomain

/// Extracts failure signals off an `AVPlayerItem` at the AVFoundation boundary and hands them to
/// the provider layer, which words them per its own HTTP-code contract. Nothing above this layer
/// sees raw error objects — only meanings.
nonisolated enum PlaybackFailureDiagnostics {
  static func kind(for item: AVPlayerItem) -> PlaybackFailureKind {
    let error = item.error as NSError?
    let event = item.errorLog()?.events.last
    let refused = event?.errorStatusCode == 403
      || event?.errorComment?.localizedCaseInsensitiveContains("403") == true
      || (error?.domain == NSURLErrorDomain && error?.code == NSURLErrorNoPermissionsToReadFile)
    return refused ? .forbidden : .terminal
  }

  /// The raw failure signal off the item, handed to the provider layer for wording.
  static func signal(for item: AVPlayerItem) -> (nsError: NSError?, statusCode: Int?) {
    (item.error as NSError?, item.errorLog()?.events.last?.errorStatusCode)
  }
}
