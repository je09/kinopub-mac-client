//
//  InlinePlayerView.swift
//  PTV
//
//  An embedded (non-modal) 16:9 player with native controls and a fullscreen toggle,
//  used by the wide-screen Sport layout to play a live channel right in the third column.
//

import SwiftUI
import AVKit
import AVFoundation
import PTVUI

struct InlinePlayerView: View {
  @Environment(\.kinoRemoteVideoPlaybackEnabled) private var remoteVideoPlaybackEnabled

  let url: URL

  @ViewBuilder
  var body: some View {
    Group {
      if remoteVideoPlaybackEnabled {
        PlatformInlinePlayer(url: url)
      } else {
        Color.black
      }
    }
    .aspectRatio(16.0 / 9.0, contentMode: .fit)
    .background(Color.black)
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
  }
}

#if os(macOS)
struct PlatformInlinePlayer: NSViewRepresentable {
  let url: URL
  
  func makeNSView(context: Context) -> AVPlayerView {
    let view = AVPlayerView()
    view.player = AVPlayer(url: url)
    view.controlsStyle = .inline
    view.showsFullScreenToggleButton = true
    view.allowsPictureInPicturePlayback = true
    view.player?.play()
    return view
  }
  
  func updateNSView(_ view: AVPlayerView, context: Context) {}
  
  static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
    view.player?.pause()
    view.player = nil
  }
}
#else
struct PlatformInlinePlayer: UIViewControllerRepresentable {
  let url: URL

  func makeUIViewController(context: Context) -> AVPlayerViewController {
    let controller = AVPlayerViewController()
    controller.player = AVPlayer(url: url)
    controller.allowsPictureInPicturePlayback = true
    controller.player?.play()
    return controller
  }

  func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

  static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
    controller.player?.pause()
    controller.player = nil
  }
}
#endif
