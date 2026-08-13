//
//  DownloadsView.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 22.07.2023.
//

import AppKit
import SwiftUI
import KinoPubKit
import KinoPubUI

struct DownloadsView: View {
  
  @EnvironmentObject var navigationState: NavigationState
  @EnvironmentObject var errorHandler: ErrorHandler
  @Environment(\.featureFactories) private var injectedFeatures
  private var features: FeatureFactories { injectedFeatures.requiredFeatureFactories }
  @StateObject private var catalog: DownloadsCatalog
  @Environment(\.sectionEmbedded) private var sectionEmbedded
  @State private var showStorage = false
  
  init(catalog: @autoclosure @escaping () -> DownloadsCatalog) {
    _catalog = StateObject(wrappedValue: catalog())
  }
  
  var body: some View {
    if sectionEmbedded {
      sectionContent
    } else {
      NavigationStack(path: $navigationState.downloadsRoutes) {
        sectionContent.routeDestinations()
      }
    }
  }
  
  private var sectionContent: some View {
    ZStack {
      if catalog.isEmpty {
        emptyView
      } else {
        downloadsList
      }
    }
    .kinoScreen("Downloads".localized)
    .onAppear(perform: {
      catalog.refresh()
    })
    .sheet(isPresented: $showStorage, onDismiss: { catalog.refresh() }) {
      StorageBreakdownView(store: features.downloads.makeStorageStore())
    }
  }
  
  private var hasActive: Bool { !catalog.activeDownloads.isEmpty }
  private var hasCompleted: Bool { !catalog.downloadedItems.isEmpty }
  
  var downloadsList: some View {
    List {
      if hasActive {
        Section {
          activeDownloadsList
        } header: {
          sectionHeader("Active")
        }
      }
      if hasCompleted {
        Section {
          downloadedFilesList
        } header: {
          sectionHeader("Downloaded")
        }
      }
      if catalog.totalBytes > 0 {
        Button {
          showStorage = true
        } label: {
          HStack {
            Image(systemName: "internaldrive")
            Text("Storage used".localized)
            Spacer()
            Text(catalog.totalBytes.formatted(.byteCount(style: .file)))
              .foregroundStyle(Color.KinoPub.subtitle)
            Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(Color.KinoPub.subtitle)
          }
          .font(.system(size: 14, weight: .medium))
          .foregroundStyle(Color.KinoPub.text)
        }
        .listRowBackground(Color.clear)
      }
    }
    .listStyle(.inset)
    .scrollContentBackground(.hidden)
    .background(Color.KinoPub.background)
  }
  
  /// Floating glass-capsule section header — matches the History sticky headers (Liquid Glass on OS 26).
  private func sectionHeader(_ key: String) -> some View {
    Text(key.localized)
      .font(.system(size: 14, weight: .semibold))
      .foregroundStyle(Color.KinoPub.text)
      .textCase(nil)
      .padding(.horizontal, 14)
      .padding(.vertical, 7)
      .glassCapsule()
    // Match the History sticky headers' left indent (20pt), not the List's default tight inset.
      .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 6, trailing: 4))
      .listRowBackground(Color.clear)
  }
  
  /// `NavigationLink` in a macOS `List` row can lose the click to the row itself, so push directly.
  private func playRow<Label: View>(_ route: Route, @ViewBuilder label: () -> Label) -> some View {
    Button {
      navigationState.downloadsRoutes.append(route)
    } label: {
      label()
    }
    .buttonStyle(.plain)
  }
  
  var activeDownloadsList: some View {
    // In-progress downloads are NOT navigable (file isn't ready) — so the pause/resume button
    // is tappable instead of the whole row opening the player.
    ForEach(catalog.activeDownloads, id: \.url) { download in
      DownloadedItemView(
        mediaItem: download.metadata,
        progress: download.progress,
        speed: download.speed,
        remaining: download.remainingTime
      ) { _ in
        catalog.toggle(download: download)
      }
      .contextMenu {
        Button {
          catalog.toggle(download: download)
        } label: {
          Label(download.state == .inProgress ? "Pause" : "Resume",
                systemImage: download.state == .inProgress ? "pause" : "play")
        }
        detailLink(for: download.metadata)
        Divider()
        Button(role: .destructive) {
          catalog.cancel(download)
        } label: {
          Label("Cancel Download", systemImage: "xmark.circle")
        }
      }
    }
    .onDelete(perform: { indexSet in
      catalog.deleteActiveDownload(at: indexSet)
    })
    .listRowBackground(Color.KinoPub.background)
  }
  
  var downloadedFilesList: some View {
    ForEach(catalog.downloadedItems, id: \.originalURL) { fileInfo in
      playRow(Route.player(fileInfo.metadata)) {
        DownloadedItemView(
          mediaItem: fileInfo.metadata,
          progress: nil,
          fileSize: catalog.byteSize(for: catalog.localFileURL(for: fileInfo))
        ) { _ in }
      }
      .contextMenu {
        Button {
          navigationState.downloadsRoutes.append(.player(fileInfo.metadata))
        } label: {
          Label("Play".localized, systemImage: "play.fill")
        }
        detailLink(for: fileInfo.metadata)
        Button {
          NSWorkspace.shared.activateFileViewerSelecting([catalog.localFileURL(for: fileInfo)])
        } label: {
          Label("Show in Finder", systemImage: "folder")
        }
        Divider()
        Button(role: .destructive) {
          catalog.delete(fileInfo)
        } label: {
          Label("Delete Download", systemImage: "trash")
        }
      }
    }
    .onDelete(perform: { indexSet in
      catalog.deleteDownloadedItem(at: indexSet)
    })
    .listRowBackground(Color.KinoPub.background)
  }
  
  /// Long-press menu entry to jump from a download to its movie/series detail page.
  /// `DownloadMeta.id` is the series/movie content id, so detailsByID opens the right title.
  @ViewBuilder
  private func detailLink(for meta: DownloadMeta) -> some View {
    // A series episode always carries a season/episode number; a movie has neither — reliable even
    // for older saved entries whose `episode` label may be wrong.
    let isSeries = meta.metadata.season != nil || meta.metadata.video != nil
    NavigationLink(value: Route.detailsByID(meta.id)) {
      Label(
        isSeries ? "Go to Series".localized : "Go to Movie".localized,
        systemImage: "info.circle")
    }
  }
  
  var emptyView: some View {
    EmptyStateView(systemImage: "arrow.down.circle", title: "You don't have any downloads yet".localized)
      .background(Color.KinoPub.background)
  }
}

// MARK: - Storage breakdown

/// Native macOS storage breakdown for downloads, cache, EPG data, and other app files.
struct StorageBreakdownView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var store: StorageBreakdownStore

  init(store: @autoclosure @escaping () -> StorageBreakdownStore) {
    _store = StateObject(wrappedValue: store())
  }
  
  var body: some View {
    NavigationStack {
      List {
        if let usage = store.usage {
          Section {
            row("Downloads".localized, usage.downloads)
            row("Image cache".localized, usage.imageCache)
            row("EPG", usage.epg)
            row("Other".localized, usage.other)
          }
          Section {
            HStack {
              Text("Total".localized).bold()
              Spacer()
              Text(store.format(usage.total)).bold()
            }
          }
          Section {
            Button("Clear image cache".localized, action: store.clearImageCache)
            Button("Clear EPG cache".localized, action: store.clearEPGCache)
          }
          .disabled(store.isBusy)
        } else {
          HStack {
            Spacer(); ProgressView(); Spacer()
          }
        }
      }
      .navigationTitle("Storage".localized)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done".localized) { dismiss() }
        }
      }
    }
    .toast(message: $store.toast)
    .onAppear(perform: store.load)
  }
  
  private func row(_ title: String, _ bytes: Int64) -> some View {
    HStack {
      Text(title)
      Spacer()
      Text(store.format(bytes)).foregroundStyle(Color.KinoPub.subtitle)
    }
  }
}

struct DownloadsView_Previews: PreviewProvider {
  static var previews: some View {
    let dependencies = AppDependencies.preview()
    return DownloadsView(catalog: dependencies.featureFactories.downloads.makeCatalog())
      .appPreviewEnvironment(dependencies)
  }
}
