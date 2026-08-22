import Foundation

/// Transport-only failures. Metadata intentionally excludes request bodies and credentials.
public enum APIClientError: Error {
  case urlError
  case invalidUrlParams
  case invalidRequest(String)
  case networkError(Error)
  case transport(Error)
  case httpError(statusCode: Int, retryAfter: TimeInterval?)
  case backendError(BackendError)
  case decodingError(Error)
  case cancelled
}

extension APIClientError: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case .urlError: return "The server URL is invalid."
    case .invalidUrlParams, .invalidRequest: return "The request contains invalid URL parameters."
    case .cancelled: return "The request was cancelled."
    case .networkError(let error), .transport(let error):
      guard let backendError = error as? BackendError else {
        return Self.networkMessage(for: error)
      }
      return APIClientError.backendError(backendError).errorDescription
    case .backendError(let backendError):
      if let description = backendError.errorDescription, !description.isEmpty { return description }
      switch backendError.errorCode {
      case .authorizationPending: return "Device authorization is still pending."
      case .slowDown: return "The server asked the app to check less frequently."
      case .expiredToken: return "The device activation code expired."
      case .accessDenied: return "Device activation was denied."
      case .invalidClient: return "The app is not recognized by the KinoPub server."
      case .unauthorized: return "The KinoPub session is not authorized."
      default: return "KinoPub server error: \(backendError.errorCode.rawValue)"
      }
    case .httpError(let statusCode, let retryAfter):
      // kino.pub signals rate limiting with 403 instead of 429.
      if statusCode == 429 || statusCode == 403 {
        if let retryAfter {
          return String(
            format: NSLocalizedString("Too many requests. Try again in %@ seconds.", comment: "API error"),
            "\(Int(retryAfter.rounded(.up)))")
        }
        return NSLocalizedString("Too many requests. Please try again shortly.", comment: "API error")
      }
      if statusCode == 401 {
        return NSLocalizedString("The KinoPub session expired. Sign in again.", comment: "API error")
      }
      if statusCode == 404 {
        return NSLocalizedString("The requested content was not found on KinoPub.", comment: "API error")
      }
      if (500..<600).contains(statusCode) {
        return NSLocalizedString("The KinoPub server is having problems. Try again later.", comment: "API error")
      }
      return String(
        format: NSLocalizedString("The KinoPub server returned HTTP %@.", comment: "API error"),
        "\(statusCode)")
    case .decodingError:
      return NSLocalizedString("The KinoPub server returned an unexpected response.", comment: "API error")
    }
  }

  private static func networkMessage(for error: Error) -> String {
    let nsError = error as NSError
    guard nsError.domain == NSURLErrorDomain else {
      return String(
        format: NSLocalizedString("A network error occurred: %@", comment: "API error"),
        error.localizedDescription)
    }
    switch nsError.code {
    case NSURLErrorNotConnectedToInternet:
      return NSLocalizedString("No internet connection. Check your connection and try again.", comment: "API error")
    case NSURLErrorTimedOut:
      return NSLocalizedString("The request timed out. Try again.", comment: "API error")
    case NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost:
      return NSLocalizedString("Couldn't reach the KinoPub server. Try again.", comment: "API error")
    case NSURLErrorNetworkConnectionLost:
      return NSLocalizedString("The connection was lost. Try again.", comment: "API error")
    default:
      return String(
        format: NSLocalizedString("A network error occurred (%@).", comment: "API error"),
        "\(nsError.domain) \(nsError.code)")
    }
  }
}
