//
//  PlayerContinueWatchingView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 13.11.2023.
//

import Foundation
import SwiftUI
import KinoPubUI

struct PlayerContinueWatchingView: View {
  
  var time: TimeInterval
  var onContinueWatching: () -> Void
  var onCancelContinueWatching: () -> Void
  
  var body: some View {
    VStack {
      Text("Continue Watching".localized)
        .font(Font.KinoPub.small)
      Text(formatTimeInterval(time))
        .font(Font.KinoPub.small)
      HStack {
        KinoPubButton(title: "Yes".localized, color: .blue) {
          onContinueWatching()
        }.frame(width: 60, height: 30)
        KinoPubButton(title: "\("No".localized)", color: .green) {
          onCancelContinueWatching()
        }.frame(width: 60, height: 30)
      }
    }
  }
  
  func formatTimeInterval(_ interval: TimeInterval) -> String {
    Swift.Duration.seconds(interval).formatted(
      .time(pattern: .hourMinuteSecond(padHourToLength: 2)))
  }
  
}
