//
//  ToastContentView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 27.07.2023.
//

import Foundation
import SwiftUI

public struct ToastContentView: View {

  public var message: ToastMessage

  public init(message: ToastMessage) {
    self.message = message
  }

  public var body: some View {
    HStack(spacing: 9) {
      Image(systemName: message.style.icon)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(message.style.iconColor)
      Text(message.text)
        .font(.system(size: 14, weight: .semibold))
        .fixedSize(horizontal: false, vertical: true)
    }
    .foregroundStyle(Color.primary)
    .padding(.horizontal, 16)
    .frame(minHeight: 42)
    .systemGlass(in: Capsule())
    .shadow(color: .black.opacity(0.28), radius: 14, y: 5)
  }
}
