//
//  PlaybackFailureDiagnostics.swift
//  KinoPubAppleClient
//
//  Failure classification for AVPlayerItem errors, consumed by `PlayerManager` when deciding whether
//  a failed remote stream is a forbidden (expired signed URL) playback that can be recovered by
//  refreshing the source, versus a terminal failure to surface to the user.
//
//  The 403 status only exists on the AVFoundation error log, so the classification reads it at the
//  player boundary — but the recovery *decision* lives in `PlayerManager`, above this layer.
//

import AVFoundation
import Foundation

/// Semantic verdict for a failed `AVPlayerItem`, produced at the AVFoundation boundary. Nothing
/// above this layer sees HTTP status codes — only the meaning.
nonisolated enum PlaybackFailureKind: Equatable {
  /// The stream refused playback (expired/invalid signed URL) — refresh the source and retry.
  case forbidden
  /// Any other failure — surface the diagnostic message.
  case terminal
}

nonisolated enum PlaybackFailureDiagnostics {
  static func kind(for item: AVPlayerItem) -> PlaybackFailureKind {
    let error = item.error as NSError?
    let event = item.errorLog()?.events.last
    let refused = event?.errorStatusCode == 403
      || event?.errorComment?.localizedCaseInsensitiveContains("403") == true
      || (error?.domain == NSURLErrorDomain && error?.code == NSURLErrorNoPermissionsToReadFile)
    return refused ? .forbidden : .terminal
  }

  static func message(for item: AVPlayerItem) -> String {
    var parts: [String] = []
    if let error = item.error as NSError? {
      parts.append("\(error.domain) \(error.code)")
      parts.append(error.localizedDescription)
      if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
        parts.append("underlying \(underlying.domain) \(underlying.code)")
      }
    }
    if let event = item.errorLog()?.events.last {
      if let comment = event.errorComment, !comment.isEmpty { parts.append(comment) }
      parts.append("status \(event.errorStatusCode)")
    }
    return parts.isEmpty ? "Unknown playback error" : parts.joined(separator: "\n")
  }
}
