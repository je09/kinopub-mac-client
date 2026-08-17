//
//  AppDelegate.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.07.2023.
//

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

  /// Replaces SwiftUI's invisible scene-title entry in the Dock menu with a semantic media action,
  /// matching TV.app. Playback is disabled until the app exposes a resumable item to the delegate.
  func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    let menu = NSMenu()
    let play = NSMenuItem(title: "Play".localized, action: nil, keyEquivalent: "")
    play.isEnabled = false
    menu.addItem(play)
    return menu
  }

  /// Closing the last window quits the app, including from the activation screen.
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
