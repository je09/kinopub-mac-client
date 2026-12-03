//
//  AppDelegate.swift
//  PTV
//

#if os(macOS)
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
  var imageCacheMaintenance: @Sendable () -> Void = {}
  private var windowObservers: [NSObjectProtocol] = []
  private var toolbarMouseMonitor: Any?
  private var maintenanceTask: DispatchWorkItem?

  func applicationWillTerminate(_ notification: Notification) {
    // Balance the observers/monitor registered at launch.
    windowObservers.forEach(NotificationCenter.default.removeObserver)
    if let toolbarMouseMonitor {
      NSEvent.removeMonitor(toolbarMouseMonitor)
    }
    maintenanceTask?.cancel()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    // Let startup image reads win the cache I/O queue. A maintenance scan on every launch used to
    // serialize ahead of them, making an already-cached Home screen look like a cold network load.
    let imageCacheMaintenance = imageCacheMaintenance
    let maintenanceTask = DispatchWorkItem(block: imageCacheMaintenance)
    self.maintenanceTask = maintenanceTask
    DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: maintenanceTask)

    // TV.app's Dock menu contains media actions, not a duplicate entry for its only main window.
    // SwiftUI creates that window after launch, so exclude each subsequently created app window.
    windowObservers.append(
      NotificationCenter.default.addObserver(
        forName: NSWindow.didBecomeKeyNotification,
        object: nil,
        queue: .main
      ) { notification in
        guard let window = notification.object as? NSWindow else { return }
        Task { @MainActor in
          window.isExcludedFromWindowsMenu = true
          Self.disableTitlebarButtonFocus(in: window)
          DispatchQueue.main.async { Self.disableTitlebarButtonFocus(in: window) }
        }
      })
    NSApp.windows.forEach {
      $0.isExcludedFromWindowsMenu = true
      Self.disableTitlebarButtonFocus(in: $0)
    }

    // Full-size content windows report titlebar clicks inside `contentLayoutRect`, so coordinates
    // cannot distinguish toolbar controls. Inspect the actual responder hierarchy instead.
    toolbarMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { event in
      guard let window = event.window else { return event }
      DispatchQueue.main.async { [weak window] in
        guard let window, let button = window.firstResponder as? NSButton,
              !Self.isContentControl(button, in: window)
        else { return }
        button.focusRingType = .none
        button.refusesFirstResponder = true
        window.makeFirstResponder(window.contentView)
      }
      return event
    }
  }

  private static func disableTitlebarButtonFocus(in window: NSWindow) {
    guard let frameView = window.contentView?.superview else { return }
    configureButtons(in: frameView, contentView: window.contentView)
  }

  private static func configureButtons(in view: NSView, contentView: NSView?) {
    if let button = view as? NSButton,
       contentView.map({ !button.isDescendant(of: $0) }) ?? true
    {
      button.focusRingType = .none
      button.refusesFirstResponder = true
    }
    view.subviews.forEach { configureButtons(in: $0, contentView: contentView) }
  }

  private static func isContentControl(_ view: NSView, in window: NSWindow) -> Bool {
    guard let contentView = window.contentView else { return false }
    return view === contentView || view.isDescendant(of: contentView)
  }

  /// Replaces SwiftUI's invisible scene-title entry in the Dock menu with semantic media actions,
  /// matching TV.app. The Dock rebuilds this menu on every click, so the items reflect the live
  /// player: play/pause toggles the current item, and episode navigation appears only when the
  /// playback queue has somewhere to go. Without a player, "Play" stays disabled.
  func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    let menu = NSMenu()
    menu.autoenablesItems = false
    guard let player = DockPlaybackCenter.shared.player else {
      let play = NSMenuItem(title: "Play".localized, action: nil, keyEquivalent: "")
      play.isEnabled = false
      menu.addItem(play)
      return menu
    }

    // The item title tells the user *what* they are about to resume — the Dock menu can be the
    // only visible surface when the player window is behind other apps.
    let title = NSMenuItem(title: player.playerTitle, action: nil, keyEquivalent: "")
    title.isEnabled = false
    menu.addItem(title)
    menu.addItem(.separator())

    let toggle = NSMenuItem(
      title: (player.isPlaying ? "Pause" : "Play").localized,
      action: #selector(togglePlayback),
      keyEquivalent: "")
    toggle.target = self
    menu.addItem(toggle)

    if player.hasPreviousEpisode || player.hasNextEpisode {
      let previous = NSMenuItem(
        title: "Previous Episode".localized,
        action: #selector(playPreviousEpisode),
        keyEquivalent: "")
      previous.target = self
      previous.isEnabled = player.hasPreviousEpisode
      menu.addItem(previous)

      let next = NSMenuItem(
        title: "Next Episode".localized,
        action: #selector(playNextEpisode),
        keyEquivalent: "")
      next.target = self
      next.isEnabled = player.hasNextEpisode
      menu.addItem(next)
    }
    return menu
  }

  @MainActor @objc private func togglePlayback() {
    DockPlaybackCenter.shared.player?.togglePlayback()
  }

  @MainActor @objc private func playPreviousEpisode() {
    DockPlaybackCenter.shared.player?.playPreviousEpisode()
  }

  @MainActor @objc private func playNextEpisode() {
    DockPlaybackCenter.shared.player?.playNextEpisode()
  }

  /// Closing the last window quits the app, including from the activation screen.
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// The bridge between the player (owned by the player window's view tree) and AppKit surfaces that
/// live outside SwiftUI — currently the Dock menu. The reference is weak, so a torn-down player
/// leaves nothing behind and the menu falls back to its disabled state.
@MainActor
final class DockPlaybackCenter {
  static let shared = DockPlaybackCenter()

  private(set) weak var player: PlayerManager?

  func register(_ player: PlayerManager) {
    self.player = player
  }

  func unregister(_ player: PlayerManager) {
    guard self.player === player else { return }
    self.player = nil
  }
}
#else
import AVFoundation
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
  var imageCacheMaintenance: @Sendable () -> Void = {}

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    imageCacheMaintenance()
    let audioSession = AVAudioSession.sharedInstance()
    try? audioSession.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay])
    try? audioSession.setActive(true)
    return true
  }
}

@MainActor
final class DockPlaybackCenter {
  static let shared = DockPlaybackCenter()
  func register(_ player: PlayerManager) {}
  func unregister(_ player: PlayerManager) {}
}
#endif
