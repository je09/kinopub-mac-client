//
//  ProviderUnavailableView.swift
//  KinoPubAppleClient
//
//  Typed unavailable state for a content route whose provider capability is not yet wired.
//  Presentation renders this instead of silently failing or branching on provider names.
//

import SwiftUI
import KinoPubDomain

struct ProviderUnavailableView: View {
  let providerID: ProviderID

  var body: some View {
    VStack(spacing: 10) {
      Image(systemName: "shippingbox")
        .font(.system(size: 34))
        .foregroundStyle(Color.KinoPub.subtitle)
      Text("Provider not available".localized)
        .font(.headline)
      Text(String(
        format: "This content comes from a provider that isn't configured yet (\"%@\").".localized,
        providerID.description))
        .font(.callout)
        .foregroundStyle(Color.KinoPub.subtitle)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 320)
    }
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .kinoScreen("Unavailable")
  }
}
