//
//  Sidebar.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 11.08.2023.
//

import SwiftUI
import KinoPubBackend
import KinoPubKit
import KinoPubUI

struct Sidebar: View {
  @Binding var selection: SidebarItem?
  
  @EnvironmentObject private var navigationState: NavigationState
  @EnvironmentObject private var networkMonitor: NetworkMonitor
  @EnvironmentObject private var appearance: AppearanceSettings
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  
  var body: some View {
    List(selection: selectionBinding) {
      Section {
        ForEach(SidebarItem.appleTVPrimary) { row($0) }
      }

      Section {
        ForEach(SidebarItem.appleTVLibrary) { row($0) }
      } header: {
        sectionHeader("Library")
      }
    }
    .listStyle(.sidebar)
    // Apple TV keeps selection neutral and reserves the app accent for the selected symbol.
    .tint(AppleTVLayout.sidebarSelection)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      profileRow
    }
    .environment(\.defaultMinListRowHeight, appearance.sidebarDensity.rowHeight)
    .modifier(
      SidebarBackground(
        style: appearance.sidebarAppearance,
        accent: appearance.accent.color)
    )
    .navigationTitle(Text(verbatim: "\u{200B}"))
    .navigationSplitViewColumnWidth(
      min: AppleTVLayout.sidebarWidth,
      ideal: AppleTVLayout.sidebarWidth,
      max: AppleTVLayout.sidebarWidth
    )
    .animation(
      reduceMotion ? nil : .easeInOut(duration: 0.2),
      value: appearance.sidebarDensity)
    .animation(
      reduceMotion ? nil : .easeInOut(duration: 0.2),
      value: appearance.sidebarAppearance)
  }
  
  private var selectionBinding: Binding<SidebarItem?> {
    Binding(
      get: { selection },
      set: { newValue in
        selection = newValue
        if let newValue { navigationState.popToRoot(for: newValue) }
      }
    )
  }
  
  private var profileRow: some View {
    Button {
      selection = .profile
      navigationState.popToRoot(for: .profile)
    } label: {
      Label {
        Text("Profile".localized)
          .foregroundStyle(selection == .profile ? Color.white : Color.primary)
        Spacer(minLength: 0)
      } icon: {
        Image(systemName: "person.crop.circle.fill")
          .font(.system(size: 34))
          .symbolRenderingMode(.hierarchical)
          .foregroundStyle(selection == .profile ? appearance.accent.color : Color.secondary)
          .frame(width: 38)
      }
      .padding(.horizontal, 8)
      .frame(height: 44)
      .contentShape(Rectangle())
      .background {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
          .fill(selection == .profile ? AppleTVLayout.sidebarSelection : Color.clear)
      }
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
    .frame(height: 52)
  }
  
  @ViewBuilder
  private func sectionHeader(_ title: String) -> some View {
    if appearance.showsSectionHeaders {
      Text(title.localized)
    }
  }
  
  private func row(_ item: SidebarItem) -> some View {
    let locked = !networkMonitor.isOnline && !item.isAvailableOffline
    let selected = selection == item
    let foreground = selected ? Color.white : Color.primary
    return Label {
      HStack {
        Text(item.title.localized)
        if locked {
          Spacer(minLength: 6)
          Image(systemName: "lock.fill")
            .font(.caption2)
            .accessibilityLabel("Needs a connection".localized)
        }
      }
      .foregroundStyle(locked ? Color.secondary : foreground)
    } icon: {
      Image(systemName: item.systemImage)
        .symbolRenderingMode(.hierarchical)
        .foregroundStyle(locked ? Color.secondary : selected ? appearance.accent.color : Color.secondary)
        .frame(width: 18)
    }
    .tag(item)
    .disabled(locked)
    .help(locked ? "Needs a connection".localized : item.title.localized)
  }
  
}

private struct SidebarBackground: ViewModifier {
  let style: SidebarAppearance
  let accent: Color
  
  @ViewBuilder
  func body(content: Content) -> some View {
    switch style {
    case .system:
#if compiler(>=6.2)
      if #available(macOS 26.0, *) {
        // NavigationSplitView supplies its own floating glass platter. An additional material here
        // hides the detail view's backgroundExtensionEffect instead of letting artwork refract
        // beneath the sidebar.
        content.scrollContentBackground(.hidden)
      } else {
        legacySystemBackground(content)
      }
#else
      legacySystemBackground(content)
#endif
    case .tinted:
      content
        .scrollContentBackground(.hidden)
        .background {
          LinearGradient(
            colors: [accent.opacity(0.14), Color.KinoPub.background.opacity(0.92)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing)
            .ignoresSafeArea(.container, edges: .top)
        }
    case .solid:
      content
        .scrollContentBackground(.hidden)
        .background {
          Color.KinoPub.background
            .ignoresSafeArea(.container, edges: .top)
        }
    }
  }

  private func legacySystemBackground(_ content: Content) -> some View {
    content
      .scrollContentBackground(.hidden)
      .background {
        Rectangle()
          .fill(.ultraThinMaterial)
          .ignoresSafeArea(.container, edges: .top)
      }
  }
}

struct Sidebar_Previews: PreviewProvider {
  struct Preview: View {
    @State private var selection: SidebarItem? = .new
    
    var body: some View {
      Sidebar(selection: $selection)
    }
  }
  
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return NavigationSplitView {
      Preview()
    } detail: {
      Text("Detail")
    }
    .appPreviewEnvironment(dependencies)
  }
}
