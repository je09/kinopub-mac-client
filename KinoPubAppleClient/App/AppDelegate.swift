//
//  AppDelegate.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 24.07.2023.
//

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
  var imageCacheMaintenance: @Sendable () -> Void = {}

  func applicationDidFinishLaunching(_ notification: Notification) {
    // Let startup image reads win the cache I/O queue. A maintenance scan on every launch used to
    // serialize ahead of them, making an already-cached Home screen look like a cold network load.
    let imageCacheMaintenance = imageCacheMaintenance
    DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: imageCacheMaintenance)
  }

  /// Closing the last window quits the app, including from the activation screen.
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
