import Foundation

nonisolated enum ThreeDMode: String, CaseIterable, Identifiable, Sendable {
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

nonisolated enum WatchMode: Hashable, Sendable {
  case media
  case trailer
}

nonisolated enum PlaybackState: Equatable, Sendable {
  case preparing
  case ready
  case playing
  case paused
  case buffering
  case recovering(attempt: Int)
  case failed(String)
  case finished
}

nonisolated enum PlaybackRecoverySource: String, CaseIterable, Equatable, Sendable {
  case hls4
  case hls2
  case http
}

struct PlaybackQueueNavigator<Item: Identifiable> where Item.ID: Equatable {
  let items: [Item]

  func adjacent(to currentID: Item.ID, offset: Int) -> Item? {
    guard let index = items.firstIndex(where: { $0.id == currentID }),
          items.indices.contains(index + offset)
    else { return nil }
    return items[index + offset]
  }

  func availability(for currentID: Item.ID) -> (previous: Bool, next: Bool) {
    guard let index = items.firstIndex(where: { $0.id == currentID }) else { return (false, false) }
    return (index > 0, index + 1 < items.count)
  }
}

enum PlaybackResumePosition {
  /// Local-first: the device's own watch history is the source of truth; the server value only
  /// fills in when this device has never watched (e.g. a fresh install or another device).
  static func best(remote: TimeInterval, local: TimeInterval) -> TimeInterval? {
    let position = local > 0 ? local : remote
    return position > 0 ? position : nil
  }
}

actor PlaybackSession {
  private(set) var state: PlaybackState = .preparing
  private(set) var recoveryAttempt = 0

  func prepare() {
    recoveryAttempt = 0
    state = .preparing
  }

  /// A ready item is proof the stream actually plays, so the recovery budget refills: the next
  /// expiry hours into a movie gets its own three attempts instead of inheriting an exhausted
  /// counter (which surfaced as an immediate, message-less "no accessible playback URL").
  func becameReady() {
    recoveryAttempt = 0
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
