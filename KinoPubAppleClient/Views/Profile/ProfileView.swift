//
//  ProfileView.swift
//  KinoPubAppleClient
//

import SwiftUI
import KinoPubBackend
import KinoPubUI

struct ProfileView: View {
  @EnvironmentObject private var account: AccountProfileState
  @Environment(\.featureFactories) private var injectedFeatures
  @Environment(\.sectionEmbedded) private var sectionEmbedded
  @Environment(\.dismiss) private var dismiss
  @StateObject private var model: ProfileModel
  @State private var showLogoutAlert = false

  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }

  init(model: @autoclosure @escaping () -> ProfileModel) {
    _model = StateObject(wrappedValue: model())
  }

  var body: some View {
    Group {
      if sectionEmbedded { profileContent } else { NavigationStack { profileContent } }
    }
    .onChange(of: model.didLogout) { done in
      if done { dismiss() }
    }
    .alert("Are you sure?", isPresented: $showLogoutAlert) {
      Button("Logout", role: .destructive) { model.logout() }
      Button("Cancel", role: .cancel) {}
    }
  }

  private var profileContent: some View {
    ZStack {
      Color.KinoPub.background.ignoresSafeArea()
      Form {
        profileHeader

        Section("Account".localized) {
          infoRow("User Name", account.userData.username)
          infoRow(
            "User Subscription",
            "\(remainingSubscriptionDuration) · \(account.userData.subscription.endDateFormatted)")
          infoRow("Registration Date", account.userData.registrationDateFormatted)
        }
        .skeleton(enabled: account.userData.skeleton ?? false)

        Section("Devices".localized) {
          NavigationLink("Devices".localized) {
            DevicesView(model: features.profile.makeDevicesModel())
          }
        }

        Section {
          Button {
            showLogoutAlert = true
          } label: {
            HStack {
              Text("Logout").foregroundStyle(model.isLoggingOut ? Color.KinoPub.subtitle : Color.red)
              if model.isLoggingOut {
                Spacer()
                ProgressView()
              }
            }
          }
          .disabled(model.isLoggingOut)
          .buttonStyle(.plain)
        }
      }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
      .frame(maxWidth: 760)
    }
    .kinoScreen("Profile".localized)
    .onAppear { account.fetch(reportErrors: true) }
  }

  private var profileHeader: some View {
    Section {
      HStack(spacing: 16) {
        CachedAsyncImage(url: account.avatarURL) { image in
          image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
          Image(systemName: "person.crop.circle.fill")
            .resizable()
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(Color.secondary)
        }
        .frame(width: 72, height: 72)
        .clipShape(Circle())

        VStack(alignment: .leading, spacing: 4) {
          Text(account.displayName)
            .font(.title2.weight(.semibold))
            .foregroundStyle(Color.KinoPub.text)
          Text("@\(account.userData.username)")
            .foregroundStyle(Color.KinoPub.subtitle)
        }
      }
      .padding(.vertical, 8)
    }
    .skeleton(enabled: account.userData.skeleton ?? false)
  }

  private var remainingSubscriptionDuration: String {
    Swift.Duration.seconds(account.userData.subscription.remainingDays * 86_400).formatted(
      .units(allowed: [.days], width: .wide))
  }

  private func infoRow(_ label: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(label.localized).foregroundStyle(Color.KinoPub.subtitle)
      Spacer(minLength: 12)
      Text(value)
        .foregroundStyle(Color.KinoPub.text)
        .multilineTextAlignment(.trailing)
    }
  }
}

struct ProfileView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return ProfileView(model: dependencies.featureFactories.profile.makeProfileModel())
      .appPreviewEnvironment(dependencies)
  }
}
