//
//  ProfileView.swift
//  PTV
//

import SwiftUI
import PTVImagePipeline
import PTVUI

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
#if os(iOS)
      if ProcessInfo.processInfo.environment["PTV_LAYOUT_SETTINGS"] == "1" {
        MobileSettingsView(
          imageCache: .live(cache: .shared),
          model: features.profile.makePreferencesSettingsModel())
      } else if sectionEmbedded {
        profileContent
      } else {
        NavigationStack { profileContent }
      }
#else
      if sectionEmbedded { profileContent } else { NavigationStack { profileContent } }
#endif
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
      Color.PTV.background.ignoresSafeArea()
      Form {
        profileHeader

        Section("Account".localized) {
          infoRow("User Name", account.profile.username)
          infoRow("User Subscription", account.profile.subscriptionSummary)
          infoRow("Registration Date", account.profile.registrationText)
        }
        .skeleton(enabled: account.profile.isSkeleton)

        Section("Devices".localized) {
          NavigationLink("Devices".localized) {
            DevicesView(model: features.profile.makeDevicesModel())
          }
        }

#if os(iOS)
        Section {
          NavigationLink("Settings".localized) {
            MobileSettingsView(
              imageCache: .live(cache: .shared),
              model: features.profile.makePreferencesSettingsModel())
          }
        }
#endif

        Section {
          Button {
            showLogoutAlert = true
          } label: {
            HStack {
              Text("Logout").foregroundStyle(model.isLoggingOut ? Color.PTV.subtitle : Color.red)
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
            .foregroundStyle(Color.PTV.text)
          Text("@\(account.profile.username)")
            .foregroundStyle(Color.PTV.subtitle)
        }
      }
      .padding(.vertical, 8)
    }
    .skeleton(enabled: account.profile.isSkeleton)
  }

  private func infoRow(_ label: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(label.localized).foregroundStyle(Color.PTV.subtitle)
      Spacer(minLength: 12)
      Text(value)
        .foregroundStyle(Color.PTV.text)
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
