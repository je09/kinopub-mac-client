//
//  AuthView.swift
//  PTV
//

import SwiftUI
import PTVUI
#if canImport(AppKit)
import AppKit
#endif

/// A full-window macOS activation experience. Native window controls remain the only close affordance;
/// the content follows the familiar sign-in layout of one focused task, one prominent action, and a
/// clearly selectable device code.
struct AuthView: View {
  
  @StateObject var model: AuthModel
  @EnvironmentObject var errorHandler: ErrorHandler
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var copied = false
  @State private var copyResetTask: Task<Void, Never>?
  
  init(model: @autoclosure @escaping () -> AuthModel) {
    _model = StateObject(wrappedValue: model())
  }
  
  var body: some View {
    Group {
#if os(iOS)
      ZStack {
        Color.PTV.background.ignoresSafeArea()

        GeometryReader { proxy in
          ScrollView {
            VStack {
              Spacer(minLength: 24)
              activationCore
                .frame(maxWidth: 420)
                .padding(.horizontal, 24)
              Spacer(minLength: 24)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: proxy.size.height)
          }
        }
      }
#else
      ScrollView {
        activationCore
          .frame(maxWidth: 420)
          .frame(maxWidth: .infinity)
          .padding(.horizontal, 32)
          .padding(.vertical, 64)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
#endif
    }
    .accessibilityIdentifier(AccessibilityID.authScreen)
    .interactiveDismissDisabled(true)
    .task { model.fetchDeviceCode() }
    .handleError(state: $errorHandler.state)
    .onDisappear { copyResetTask?.cancel() }
  }

  private var activationCore: some View {
    VStack(spacing: 24) {
      activationIcon

      VStack(spacing: 8) {
        Text("Auth_CodeActivationTitle")
          .font(.title.weight(.semibold))
          .foregroundStyle(Color.PTV.text)

        Text("Open the activation page, sign in to kino.pub, and enter this code.")
          .font(.body)
          .foregroundStyle(Color.PTV.subtitle)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
      }

      deviceCodePanel

      Button(action: model.openActivationURL) {
        Label("Open Activation Page", systemImage: "safari")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .accessibilityIdentifier(AccessibilityID.authActivation)
      .keyboardShortcut(.defaultAction)
      .disabled(model.deviceCode.isEmpty || model.verificationURL.isEmpty)

      activationStatus
    }
  }
  
  private var activationIcon: some View {
    Image(systemName: "play.rectangle.on.rectangle.fill")
      .symbolRenderingMode(.hierarchical)
      .font(.system(size: 42, weight: .medium))
      .foregroundStyle(Color.accentColor)
      .frame(width: 76, height: 76)
      .systemGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
      .accessibilityHidden(true)
  }
  
  private var deviceCodePanel: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Auth_DeviceCode")
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Color.PTV.subtitle)
      
      if model.deviceCode.isEmpty {
        HStack(spacing: 10) {
          ProgressView().controlSize(.small)
          Text("Requesting a device code…")
            .foregroundStyle(Color.PTV.subtitle)
        }
        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
        .accessibilityIdentifier(AccessibilityID.authLoading)
      } else {
#if os(iOS)
        VStack(spacing: 16) {
          deviceCode
            .frame(maxWidth: .infinity, alignment: .center)
          copyButton
            .frame(maxWidth: .infinity)
        }
#else
        HStack(spacing: 16) {
          deviceCode
          Spacer(minLength: 8)
          copyButton
        }
#endif
      }
    }
    .padding(20)
    .frame(maxWidth: .infinity)
    .systemGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .strokeBorder(Color.primary.opacity(0.08))
    }
  }
  
  private var deviceCode: some View {
    Text(model.deviceCode)
      .font(.title.monospaced().weight(.semibold))
      .tracking(4)
      .foregroundStyle(Color.PTV.text)
      .textSelection(.enabled)
#if os(iOS)
      .lineLimit(1)
      .minimumScaleFactor(0.7)
#endif
      .accessibilityLabel("Device code")
      .accessibilityValue(model.deviceCode.map(String.init).joined(separator: " "))
      .accessibilityIdentifier(AccessibilityID.authCode)
  }

  private var copyButton: some View {
    Button {
      model.copyCode()
      copyResetTask?.cancel()
      withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { copied = true }
      copyResetTask = Task { @MainActor in
        try? await Task.sleep(for: .seconds(1.6))
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { copied = false }
      }
    } label: {
      Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
#if os(iOS)
        .frame(maxWidth: .infinity)
#endif
    }
    .buttonStyle(.bordered)
    .controlSize(.regular)
  }

  @ViewBuilder
  private var activationStatus: some View {
    if !model.deviceCode.isEmpty {
      HStack(spacing: 8) {
        if model.phase == .authorized {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(Color.green)
        } else {
          ProgressView().controlSize(.small)
        }
        Text(activationStatusText)
      }
      .font(.subheadline)
      .foregroundStyle(Color.PTV.subtitle)
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier(AccessibilityID.authStatus)
    }
  }

  private var activationStatusText: String {
    switch model.phase {
    case .slowingDown:
      return "Activation is taking longer; continuing to wait…".localized
    case .expired(let restarting) where restarting:
      return "Code expired; requesting a new code…".localized
    case .authorized:
      return "Device authorized".localized
    case .failed:
      return "Activation failed".localized
    default:
      return "Waiting for activation…".localized
    }
  }
}
