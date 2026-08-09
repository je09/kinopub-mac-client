import Foundation

enum ThreeDMode: String, CaseIterable, Identifiable {
  case off
  case sbsMono
  case sbsAnaglyph
  case ouMono
  case ouAnaglyph

  var id: String { rawValue }

  var title: String {
    switch self {
    case .off: return "3D: Off"
    case .sbsMono: return "Side-by-Side · 2D"
    case .sbsAnaglyph: return "Side-by-Side · Anaglyph"
    case .ouMono: return "Over-Under · 2D"
    case .ouAnaglyph: return "Over-Under · Anaglyph"
    }
  }

  var isSideBySide: Bool { self == .sbsMono || self == .sbsAnaglyph }
  var isAnaglyph: Bool { self == .sbsAnaglyph || self == .ouAnaglyph }
}

enum WatchMode {
  case media
  case trailer
}

enum PlaybackState: Equatable {
  case preparing
  case ready
  case playing
  case paused
  case buffering
  case recovering(attempt: Int)
  case failed(String)
  case finished
}

enum PlaybackRecoverySource: String, CaseIterable, Equatable {
  case hls4
  case hls2
  case http
}

actor PlaybackSession {
  private(set) var state: PlaybackState = .preparing
  private(set) var recoveryAttempt = 0

  func prepare() {
    recoveryAttempt = 0
    state = .preparing
  }

  func becameReady() {
    state = .ready
  }

  func rateChanged(_ rate: Float) {
    guard !isTerminal else { return }
    state = rate > 0 ? .playing : .paused
  }

  func buffering() {
    guard !isTerminal else { return }
    state = .buffering
  }

  func beginRecovery() -> PlaybackRecoverySource? {
    guard PlaybackRecoverySource.allCases.indices.contains(recoveryAttempt) else { return nil }
    let source = PlaybackRecoverySource.allCases[recoveryAttempt]
    state = .recovering(attempt: recoveryAttempt + 1)
    recoveryAttempt += 1
    return source
  }

  func recoverySucceeded() {
    state = .ready
  }

  func fail(_ message: String) {
    state = .failed(message)
  }

  func finish() {
    state = .finished
  }

  func snapshot() -> PlaybackState {
    state
  }

  private var isTerminal: Bool {
    switch state {
    case .failed, .finished: return true
    default: return false
    }
  }
}
