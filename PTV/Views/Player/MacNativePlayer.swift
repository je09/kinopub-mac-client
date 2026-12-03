//
//  MacNativePlayer.swift
//  PTV
//
//  The video surface for the standalone player window: an `AVPlayerLayer`-backed view plus the
//  window-level concerns that SwiftUI cannot express (traffic lights, aspect-locked sizing,
//  Picture in Picture, display sleep).
//

import Foundation
import SwiftUI
import AVKit
import AVFoundation
import PTVUI

#if os(macOS)
/// Publishes the AppKit surface's window-level state to `PlayerView` and routes the chrome's taps
/// back to it. `AVPlayerView` has no public Picture in Picture toggle, so the surface owns an
/// `AVPictureInPictureController` over its own layer instead.
@MainActor
final class PlayerSurfaceBridge: ObservableObject {
  @Published private(set) var isPictureInPicturePossible = false
  @Published private(set) var isPictureInPictureActive = false
  @Published private(set) var isFullScreen = false
  let isVideoZoomed = false

  var isPictureInPictureSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

  fileprivate weak var surface: PlayerSurfaceView?

  func togglePictureInPicture() {
    surface?.togglePictureInPicture()
  }

  func toggleFullScreen() {
    surface?.toggleFullScreen()
  }

  func toggleVideoZoom() {}

  fileprivate func update(isPossible: Bool, isActive: Bool) {
    if isPictureInPicturePossible != isPossible { isPictureInPicturePossible = isPossible }
    if isPictureInPictureActive != isActive { isPictureInPictureActive = isActive }
  }

  fileprivate func update(isFullScreen: Bool) {
    if self.isFullScreen != isFullScreen { self.isFullScreen = isFullScreen }
  }
}

/// The native video view. Playback controls are drawn by `PlayerView`; this owns pixels only.
struct MacNativePlayer: NSViewRepresentable {
  let player: AVPlayer
  let showsTrafficLights: Bool
  let notificationCenter: NotificationCenter
  let surface: PlayerSurfaceBridge

  func makeNSView(context: Context) -> PlayerSurfaceView {
    let view = PlayerSurfaceView()
    view.useNotificationCenter(notificationCenter)
    view.attach(surface)
    view.setPlayer(player)
    view.setTrafficLightsVisible(showsTrafficLights)
    return view
  }

  func updateNSView(_ view: PlayerSurfaceView, context: Context) {
    view.attach(surface)
    view.setPlayer(player)
    view.refreshWindowConfiguration()
    view.setTrafficLightsVisible(showsTrafficLights)
  }

  static func dismantleNSView(_ view: PlayerSurfaceView, coordinator: ()) {
    view.detach()
  }
}

/// `AVPlayerLayer` host. Chrome visibility is driven from SwiftUI (`showsTrafficLights`); what
/// stays here is what only AppKit can do: window sizing/aspect lock, traffic lights, PiP, idle
/// sleep, and trackpad scrub.
final class PlayerSurfaceView: NSView {
  private let playerLayer = AVPlayerLayer()
  private var pictureInPictureController: AVPictureInPictureController?
  private weak var bridge: PlayerSurfaceBridge?
  private weak var hostWindow: NSWindow?
  private weak var observedPlayer: AVPlayer?
  private var rateObservation: NSKeyValueObservation?
  private var presentationSizeObservation: NSKeyValueObservation?
  private var currentItemObservation: NSKeyValueObservation?
  private var pipPossibleObservation: NSKeyValueObservation?
  private var pipActiveObservation: NSKeyValueObservation?
  private var windowFocusObservers: [NSObjectProtocol] = []
  private var notificationCenter: NotificationCenter?
  private var displaySleepActivity: NSObjectProtocol?
  private var insertedFullSizeContentView = false
  private var trafficLightsVisible = true
  private var gestureSeekTarget: Double?
  private var wasPlayingBeforeGestureSeek = false
  private var gestureSeekEndWorkItem: DispatchWorkItem?

  init() {
    super.init(frame: .zero)
    playerLayer.videoGravity = .resizeAspect
    playerLayer.backgroundColor = NSColor.black.cgColor
    // Layer-hosting: assign the layer first, then opt in — the reverse order makes AppKit create
    // its own backing layer and quietly ignore this one.
    layer = playerLayer
    wantsLayer = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  isolated deinit {
    gestureSeekEndWorkItem?.cancel()
    if let notificationCenter {
      windowFocusObservers.forEach(notificationCenter.removeObserver)
    }
    stopPreventingDisplaySleep()
  }

  override var acceptsFirstResponder: Bool { true }

  func useNotificationCenter(_ notificationCenter: NotificationCenter) {
    self.notificationCenter = notificationCenter
  }

  func attach(_ bridge: PlayerSurfaceBridge) {
    guard self.bridge !== bridge else { return }
    self.bridge = bridge
    bridge.surface = self
    publishPictureInPictureState()
    bridge.update(isFullScreen: isFullScreen)
  }

  func detach() {
    if bridge?.surface === self { bridge?.surface = nil }
    pictureInPictureController?.delegate = nil
    pictureInPictureController = nil
    restoreWindowChrome()
    playerLayer.player?.pause()
    playerLayer.player = nil
  }

  // MARK: - Player

  func setPlayer(_ player: AVPlayer) {
    guard observedPlayer !== player else { return }
    observedPlayer = player
    playerLayer.player = player
    configurePictureInPicture()
    observeRate(of: player)
    observeVideoSize(of: player)
  }

  private func observeRate(of player: AVPlayer) {
    rateObservation = player.observe(\.rate, options: [.initial, .new]) { [weak self] _, _ in
      Task { @MainActor in self?.updateDisplaySleepPrevention() }
    }
  }

  /// The window is sized from the video itself, so the size has to come from the loaded item
  /// rather than the file metadata (which is unavailable for HLS until the first variant loads).
  private func observeVideoSize(of player: AVPlayer) {
    currentItemObservation = player.observe(\.currentItem, options: [.initial, .new]) { [weak self] player, _ in
      Task { @MainActor in
        guard let self else { return }
        self.presentationSizeObservation = player.currentItem?.observe(
          \.presentationSize,
           options: [.initial, .new]
        ) { [weak self] item, _ in
          let size = item.presentationSize
          Task { @MainActor in self?.applyVideoSize(size) }
        }
      }
    }
  }

  private func applyVideoSize(_ size: CGSize) {
    guard size.width > 1, size.height > 1, let window = hostWindow else { return }
    PlayerWindowSizing.apply(videoSize: size, to: window)
  }

  // MARK: - Picture in Picture

  private func configurePictureInPicture() {
    guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
    if pictureInPictureController == nil {
      pictureInPictureController = AVPictureInPictureController(playerLayer: playerLayer)
      pictureInPictureController?.delegate = self
    }
    guard let controller = pictureInPictureController else { return }
    pipPossibleObservation = controller.observe(
      \.isPictureInPicturePossible,
       options: [.initial, .new]
    ) { [weak self] _, _ in
      Task { @MainActor in self?.publishPictureInPictureState() }
    }
    pipActiveObservation = controller.observe(
      \.isPictureInPictureActive,
       options: [.initial, .new]
    ) { [weak self] _, _ in
      Task { @MainActor in self?.publishPictureInPictureState() }
    }
  }

  // MARK: - Fullscreen

  /// Whether the host window is currently in native fullscreen.
  var isFullScreen: Bool { hostWindow?.styleMask.contains(.fullScreen) ?? false }

  func toggleFullScreen() {
    hostWindow?.toggleFullScreen(nil)
  }

  /// Double-clicking the video toggles fullscreen, like every other video player on the platform.
  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 {
      toggleFullScreen()
      return
    }
    super.mouseDown(with: event)
  }

  func togglePictureInPicture() {
    guard let controller = pictureInPictureController else { return }
    if controller.isPictureInPictureActive {
      controller.stopPictureInPicture()
    } else if controller.isPictureInPicturePossible {
      controller.startPictureInPicture()
    }
  }

  private func publishPictureInPictureState() {
    bridge?.update(
      isPossible: pictureInPictureController?.isPictureInPicturePossible ?? false,
      isActive: pictureInPictureController?.isPictureInPictureActive ?? false)
  }

  // MARK: - Window chrome

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard let window else { return }
    if hostWindow !== window {
      hostWindow = window
      observeWindowFocus(window)
    }
    configureOverlayTitlebar()
    updateDisplaySleepPrevention()
    window.makeFirstResponder(self)
    // SwiftUI configures the window after the hosted view attaches; re-assert once it has.
    DispatchQueue.main.async { [weak self] in self?.refreshWindowConfiguration() }
    // The video may already have reported its size before this view had a window to resize.
    if let size = observedPlayer?.currentItem?.presentationSize { applyVideoSize(size) }
  }

  func setTrafficLightsVisible(_ visible: Bool) {
    trafficLightsVisible = visible
    guard let window = hostWindow else { return }
    setTrafficLights(hidden: !visible, in: window)
  }

  private func configureOverlayTitlebar() {
    guard let window = hostWindow else { return }
    if !window.styleMask.contains(.fullSizeContentView) {
      insertedFullSizeContentView = true
      window.styleMask.insert(.fullSizeContentView)
    }
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isRestorable = false
    enableNativeFullScreen(in: window)
    window.isMovableByWindowBackground = true
    window.toolbar?.isVisible = false
    window.backgroundColor = .black
    setTrafficLights(hidden: !trafficLightsVisible, in: window)
  }

  /// TV.app's player green button enters native fullscreen (`AXFullScreenButton`); without primary
  /// fullscreen in the collection behaviour AppKit degrades it to a plain zoom button that only
  /// maximises in place — and while already fullscreen, to one that cannot get back out.
  ///
  /// SwiftUI re-applies its own window configuration after this view attaches and again when the
  /// scene rebuilds the window, so setting this once is a race: it has to be re-asserted on every
  /// update, which is why `MacNativePlayer.updateNSView` calls back in here.
  private func enableNativeFullScreen(in window: NSWindow) {
    if !window.styleMask.contains(.resizable) {
      window.styleMask.insert(.resizable)
    }
    var behavior = window.collectionBehavior
    behavior.remove(.fullScreenNone)
    behavior.remove(.fullScreenAuxiliary)
    behavior.insert(.fullScreenPrimary)
    guard behavior != window.collectionBehavior else { return }
    window.collectionBehavior = behavior
  }

  /// Re-asserts the window configuration SwiftUI keeps overwriting. Idempotent.
  func refreshWindowConfiguration() {
    configureOverlayTitlebar()
  }

  func restoreWindowChrome() {
    stopPreventingDisplaySleep()
    guard let window = hostWindow else { return }
    // Never assign a captured style mask here. AppKit adds transient bits (notably `.fullScreen`),
    // and replacing them while SwiftUI dismantles the representable raises an NSWindow exception.
    // Remove only the bit this view actually added, and do it after the current graph transaction.
    if insertedFullSizeContentView {
      insertedFullSizeContentView = false
      DispatchQueue.main.async { [weak window] in
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        window.styleMask.remove(.fullSizeContentView)
      }
    }
    setTrafficLights(hidden: false, in: window)
  }

  private func setTrafficLights(hidden: Bool, in window: NSWindow) {
    // TV.app fades its traffic lights out with the rest of the playback chrome and brings them
    // back on the next pointer movement; `PlayerView` drives both from the same `controlsVisible`.
    // In fullscreen they live in the auto-revealing titlebar overlay, which is the only pointer
    // route back to windowed mode — hiding them there would strand the user in fullscreen.
    let hidden = hidden && !window.styleMask.contains(.fullScreen)
    window.standardWindowButton(.closeButton)?.isHidden = hidden
    window.standardWindowButton(.miniaturizeButton)?.isHidden = hidden
    window.standardWindowButton(.zoomButton)?.isHidden = hidden
  }

  // MARK: - Display sleep

  private func observeWindowFocus(_ window: NSWindow) {
    guard let center = notificationCenter else { return }
    for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
      windowFocusObservers.append(
        center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
          Task { @MainActor [weak self] in self?.updateDisplaySleepPrevention() }
        })
    }
    for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
      windowFocusObservers.append(
        center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
          Task { @MainActor [weak self] in
            guard let self else { return }
            bridge?.update(isFullScreen: isFullScreen)
            refreshWindowConfiguration()
            // Re-apply the current chrome state: the fullscreen clause above changes its meaning.
            setTrafficLightsVisible(trafficLightsVisible)
          }
        })
    }
  }

  private func updateDisplaySleepPrevention() {
    let shouldPreventSleep = hostWindow?.isKeyWindow == true && (observedPlayer?.rate ?? 0) > 0
    if shouldPreventSleep, displaySleepActivity == nil {
      displaySleepActivity = ProcessInfo.processInfo.beginActivity(
        options: .idleDisplaySleepDisabled,
        reason: "Video playback in focused window")
    } else if !shouldPreventSleep {
      stopPreventingDisplaySleep()
    }
  }

  private func stopPreventingDisplaySleep() {
    guard let displaySleepActivity else { return }
    ProcessInfo.processInfo.endActivity(displaySleepActivity)
    self.displaySleepActivity = nil
  }

  // MARK: - Trackpad scrubbing

  /// Two-finger horizontal scrolling scrubs continuously in either direction. Keep one logical
  /// target across gesture and momentum events so rapid deltas do not repeatedly seek from a stale
  /// `currentTime`; pause while scrubbing, then resume only if playback was active beforehand.
  override func scrollWheel(with event: NSEvent) {
    let horizontal = event.scrollingDeltaX
    guard abs(horizontal) > abs(event.scrollingDeltaY), abs(horizontal) > 0.01,
          let player = playerLayer.player,
          let item = player.currentItem,
          item.status == .readyToPlay
    else {
      super.scrollWheel(with: event)
      return
    }

    let duration = item.duration.seconds
    guard duration.isFinite, duration > 0 else {
      super.scrollWheel(with: event)
      return
    }

    if gestureSeekTarget == nil {
      gestureSeekTarget = player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0
      wasPlayingBeforeGestureSeek = player.rate > 0
      player.pause()
    }

    // Precise trackpad deltas are points; this gives a deliberate swipe roughly 8–15 seconds while
    // retaining frame-level control for small movements. Traditional wheel ticks move farther.
    let sensitivity = event.hasPreciseScrollingDeltas ? 0.10 : 2.0
    let target = min(max((gestureSeekTarget ?? 0) + horizontal * sensitivity, 0), max(duration - 0.05, 0))
    gestureSeekTarget = target
    player.seek(
      to: CMTime(seconds: target, preferredTimescale: 600),
      toleranceBefore: CMTime(seconds: 0.12, preferredTimescale: 600),
      toleranceAfter: CMTime(seconds: 0.12, preferredTimescale: 600))

    gestureSeekEndWorkItem?.cancel()
    let finish = DispatchWorkItem { [weak self] in self?.finishGestureSeek() }
    gestureSeekEndWorkItem = finish
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: finish)

    if event.phase == .ended || event.phase == .cancelled || event.momentumPhase == .ended {
      finishGestureSeek()
    }
  }

  private func finishGestureSeek() {
    gestureSeekEndWorkItem?.cancel()
    gestureSeekEndWorkItem = nil
    guard let player = playerLayer.player, let target = gestureSeekTarget else { return }
    gestureSeekTarget = nil
    let resume = wasPlayingBeforeGestureSeek
    wasPlayingBeforeGestureSeek = false
    player.seek(
      to: CMTime(seconds: target, preferredTimescale: 600),
      toleranceBefore: .zero,
      toleranceAfter: .zero
    ) { finished in
      guard finished, resume else { return }
      DispatchQueue.main.async { [weak player] in player?.play() }
    }
  }
}

extension PlayerSurfaceView: AVPictureInPictureControllerDelegate {
  /// The player window stays open behind PiP (`PlayerView` shows a placeholder): closing it would
  /// dismantle the SwiftUI hierarchy that owns the player PiP is rendering from.
  func pictureInPictureController(
    _ controller: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
  ) {
    hostWindow?.makeKeyAndOrderFront(nil)
    completionHandler(true)
  }
}

// MARK: - Window sizing

/// Sizes the player window from the video. The first video in a freshly opened window dictates the
/// whole frame; later ones (next episode, a title started while the window is open) keep the size
/// the user has settled on and only correct the height to the new aspect ratio.
@MainActor
enum PlayerWindowSizing {
  private static weak var sizedWindow: NSWindow?

  static func apply(videoSize: CGSize, to window: NSWindow) {
    // Fullscreen owns the frame; sizing it here would fight AppKit and strand the aspect lock.
    guard !window.styleMask.contains(.fullScreen) else { return }
    let aspect = NSSize(width: videoSize.width, height: videoSize.height)
    guard window.contentAspectRatio != aspect else { return }
    window.contentAspectRatio = aspect

    if sizedWindow === window {
      let width = window.contentRect(forFrameRect: window.frame).width
      window.setContentSize(CGSize(width: width, height: (width * videoSize.height / videoSize.width).rounded()))
      return
    }
    sizedWindow = window

    // Natural size, shrunk to fit the screen it opened on.
    let available = (window.screen ?? NSScreen.main)?.visibleFrame.size
      ?? CGSize(width: videoSize.width, height: videoSize.height)
    let scale = min(
      1,
      min(available.width * 0.9 / videoSize.width, available.height * 0.9 / videoSize.height))
    window.setContentSize(
      CGSize(width: (videoSize.width * scale).rounded(), height: (videoSize.height * scale).rounded()))
    window.center()
  }
}
#else
@MainActor
final class PlayerSurfaceBridge: ObservableObject {
  @Published private(set) var isPictureInPicturePossible = false
  @Published private(set) var isPictureInPictureActive = false
  @Published private(set) var isFullScreen = true
  @Published private(set) var isVideoZoomed = false

  var isPictureInPictureSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }
  fileprivate weak var surface: PlayerSurfaceView?

  func togglePictureInPicture() { surface?.togglePictureInPicture() }
  func toggleFullScreen() {}
  func toggleVideoZoom() {
    isVideoZoomed.toggle()
    surface?.setVideoZoomed(isVideoZoomed)
  }
  fileprivate func update(isPossible: Bool, isActive: Bool) {
    isPictureInPicturePossible = isPossible
    isPictureInPictureActive = isActive
  }
}

struct MacNativePlayer: UIViewRepresentable {
  let player: AVPlayer
  let showsTrafficLights: Bool
  let notificationCenter: NotificationCenter
  let surface: PlayerSurfaceBridge

  func makeUIView(context: Context) -> PlayerSurfaceView {
    let view = PlayerSurfaceView()
    view.attach(surface)
    view.setPlayer(player)
    return view
  }

  func updateUIView(_ view: PlayerSurfaceView, context: Context) {
    view.attach(surface)
    view.setPlayer(player)
  }

  static func dismantleUIView(_ view: PlayerSurfaceView, coordinator: ()) { view.detach() }
}

final class PlayerSurfaceView: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }

  private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
  private var pictureInPictureController: AVPictureInPictureController?
  private weak var bridge: PlayerSurfaceBridge?
  private var possibleObservation: NSKeyValueObservation?
  private var activeObservation: NSKeyValueObservation?

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .black
    playerLayer.videoGravity = .resizeAspect
  }

  required init?(coder: NSCoder) { nil }

  func attach(_ bridge: PlayerSurfaceBridge) {
    self.bridge = bridge
    bridge.surface = self
    setVideoZoomed(bridge.isVideoZoomed)
    configurePictureInPicture()
  }

  func setPlayer(_ player: AVPlayer) {
    guard playerLayer.player !== player else { return }
    playerLayer.player = player
    configurePictureInPicture()
  }

  func togglePictureInPicture() {
    guard let controller = pictureInPictureController else { return }
    controller.isPictureInPictureActive ? controller.stopPictureInPicture() : controller.startPictureInPicture()
  }

  func setVideoZoomed(_ zoomed: Bool) {
    playerLayer.videoGravity = zoomed ? .resizeAspectFill : .resizeAspect
  }

  func detach() {
    possibleObservation = nil
    activeObservation = nil
    pictureInPictureController = nil
    playerLayer.player = nil
    bridge?.surface = nil
    bridge = nil
  }

  private func configurePictureInPicture() {
    guard AVPictureInPictureController.isPictureInPictureSupported(), playerLayer.player != nil else { return }
    guard let controller = AVPictureInPictureController(playerLayer: playerLayer) else { return }
    pictureInPictureController = controller
    possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] controller, _ in
      let possible = controller.isPictureInPicturePossible
      let active = controller.isPictureInPictureActive
      Task { @MainActor [weak self] in
        self?.bridge?.update(isPossible: possible, isActive: active)
      }
    }
    activeObservation = controller.observe(\.isPictureInPictureActive, options: [.initial, .new]) { [weak self] controller, _ in
      let possible = controller.isPictureInPicturePossible
      let active = controller.isPictureInPictureActive
      Task { @MainActor [weak self] in
        self?.bridge?.update(isPossible: possible, isActive: active)
      }
    }
  }
}
#endif
