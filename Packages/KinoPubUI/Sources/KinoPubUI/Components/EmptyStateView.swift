//
//  EmptyStateView.swift
//
//
//  A single, reusable empty-state placeholder so every screen (Search, History, Bookmarks,
//  Watching, Collections, Sport, Downloads, …) shows the same centered icon + title + message.
//

import SwiftUI

public struct EmptyStateView: View {

  private let systemImage: String
  private let title: String
  private let message: String?
  private let actionTitle: String?
  private let action: (() -> Void)?

  public init(
    systemImage: String,
    title: String,
    message: String? = nil,
    actionTitle: String? = nil,
    action: (() -> Void)? = nil
  ) {
    self.systemImage = systemImage
    self.title = title
    self.message = message
    self.actionTitle = actionTitle
    self.action = action
  }

  public var body: some View {
    VStack(spacing: 10) {
      Image(systemName: systemImage)
        .font(.largeTitle.weight(.light))
        .foregroundStyle(Color.KinoPub.subtitle)
        .accessibilityHidden(true)
      Text(title)
        .font(.headline)
        .foregroundStyle(Color.KinoPub.text)
        .multilineTextAlignment(.center)
      if let message, !message.isEmpty {
        Text(message)
          .font(.subheadline)
          .foregroundStyle(Color.KinoPub.subtitle)
          .multilineTextAlignment(.center)
      }
      if let actionTitle, let action {
        Button(actionTitle, action: action)
          .buttonStyle(.borderedProminent)
          .padding(.top, 4)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding(40)
  }
}
