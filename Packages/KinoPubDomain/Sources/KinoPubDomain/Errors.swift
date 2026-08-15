import Foundation

/// Typed application errors for provider capabilities. Transport errors are mapped to these at the
/// adapter boundary; Presentation never sees raw transport failures.
public enum MediaError: Error, Equatable, Sendable {
  case notFound(ContentID)
  case unavailable(ContentID)
  case subscriptionRequired(ContentID)
  case invalidContent(ContentID)
  case transport(ProviderError)
}

public enum ProviderError: Error, Equatable, Sendable {
  case offline
  case timeout
  case httpStatus(Int)
  case decoding
  case cancelled
  case rateLimited(retryAfter: TimeInterval?)
  case unauthorized
  case unknown
}

extension MediaError: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case .notFound:
      return "Title not found."
    case .unavailable:
      return "Playback is unavailable for this title."
    case .subscriptionRequired:
      return "A subscription is required to watch this title."
    case .invalidContent:
      return "This content isn't available from this provider."
    case .transport(let providerError):
      return providerError.errorDescription
    }
  }
}

extension ProviderError: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case .offline:
      return "You're offline. Check your connection."
    case .timeout:
      return "The request timed out. Try again."
    case .httpStatus(let code):
      return "The service returned an error (HTTP \(code))."
    case .decoding:
      return "The service returned unreadable data."
    case .cancelled:
      return "The request was cancelled."
    case .rateLimited(let retryAfter):
      if let retryAfter {
        return "Too many requests. Try again in \(Int(retryAfter))s."
      }
      return "Too many requests. Try again shortly."
    case .unauthorized:
      return "The account session expired. Sign in again."
    case .unknown:
      return "An unexpected error occurred."
    }
  }
}
