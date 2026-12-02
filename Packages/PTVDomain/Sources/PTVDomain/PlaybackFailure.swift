import Foundation

/// Semantic verdict for a failed playback, produced at the player boundary (AVFoundation) and
/// consumed by recovery decisions. Nothing above the boundary sees HTTP status codes — only meaning.
public enum PlaybackFailureKind: Equatable, Sendable {
  /// The stream refused playback (expired/invalid signed URL) — refresh the source and retry.
  case forbidden
  /// Any other failure — surface the diagnostic message.
  case terminal
}

/// Provider-neutral playback failure text for the failure signals every provider shares (offline,
/// timeout, 404/410, 429, 5xx). Codes a provider interprets differently are handled in that
/// provider's own logic layer — kino.pub's 403 is a rate limit, Anime365's 403 is a missing
/// subscription — not here.
///
/// Every string is a `Localizable.xcstrings` key (English source text), translated in the app
/// catalog; the keys fall back to English when a language has no translation yet.
public enum PlaybackFailureMessage {
  public static func text(nsError: NSError?, statusCode: Int?) -> String {
    if let nsError, nsError.domain == NSURLErrorDomain {
      switch nsError.code {
      case NSURLErrorNotConnectedToInternet:
        return NSLocalizedString("No internet connection. Check your connection and try again.", comment: "Playback failure")
      case NSURLErrorTimedOut:
        return NSLocalizedString("The video is taking too long to load. Check your connection and try again.", comment: "Playback failure")
      case NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost:
        return NSLocalizedString("Couldn't reach the video server. Try again.", comment: "Playback failure")
      case NSURLErrorNetworkConnectionLost:
        return NSLocalizedString("The connection was lost while loading the video. Try again.", comment: "Playback failure")
      default:
        break
      }
    }
    if let statusCode {
      switch statusCode {
      case 404:
        return NSLocalizedString("The video is no longer available on the server.", comment: "Playback failure")
      case 410:
        return NSLocalizedString("The video was removed from the server.", comment: "Playback failure")
      case 429:
        return NSLocalizedString("Too many requests. Wait a moment and try again.", comment: "Playback failure")
      case 500..<600:
        return NSLocalizedString("The video server is having problems. Try again later.", comment: "Playback failure")
      case 400..<500:
        return NSLocalizedString("The video server refused the stream. Try again.", comment: "Playback failure")
      default:
        break
      }
    }
    // No recognizable signal: keep it readable, with the raw code for bug reports.
    let code = nsError.map { "\($0.domain) \($0.code)" }
      ?? statusCode.map { "HTTP \($0)" }
      ?? NSLocalizedString("unknown error", comment: "Playback failure")
    return String(format: NSLocalizedString("The video couldn't be played (%@). Try again.", comment: "Playback failure"), code)
  }
}