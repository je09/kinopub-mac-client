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
