import Foundation

/// Transport-only failures for the Anime365 API. Metadata intentionally excludes credentials.
public enum APIError: Error, Sendable {
  case invalidURL
  case network(Error)
  case cancelled
  case decoding(Error)
  case unauthorized        // 401
  case forbidden           // 403
  case notFound            // 404
  case rateLimited(retryAfter: TimeInterval?)  // 429
  case server(statusCode: Int)                 // 5xx
  case unexpected(statusCode: Int)
  /// A documented error envelope (`{"error": {"code": ..., "message": ...}}`) returned with an
  /// HTTP 2xx status (the API reports errors in the body, not the status).
  case backend(code: Int, message: String)
}

extension APIError: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case .invalidURL: return "The API URL is invalid."
    case .network(let error): return "A network error occurred: \(error.localizedDescription)"
    case .cancelled: return "The request was cancelled."
    case .decoding: return "The server returned data the app could not read."
    case .unauthorized: return "Authentication failed."
    case .forbidden: return "Access is forbidden."
    case .notFound: return "The requested item was not found."
    case .rateLimited: return "The API is rate-limiting requests. Try again shortly."
    case .server(let statusCode): return "The API returned a server error (\(statusCode))."
    case .unexpected(let statusCode): return "Unexpected API status \(statusCode)."
    case .backend(_, let message): return message
    }
  }
}
