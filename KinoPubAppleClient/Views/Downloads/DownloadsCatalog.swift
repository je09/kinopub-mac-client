//
//  DownloadsCatalog.swift
//  KinoPubAppleClient
//
//  Created by Kirill Kunst on 8.08.2023.
//

import Combine
import Foundation
import KinoPubKit

@MainActor
final class DownloadsCatalog: ObservableObject {
  private let downloadsDatabase: DownloadedFilesDatabase<DownloadMeta>
  private let downloadManager: DownloadManager<DownloadMeta>
  private let fileMetadata: any FileMetadataReading
  private let fileReveal: FileRevealAction
  
  @Published var downloadedItems: [DownloadedFileInfo<DownloadMeta>] = []
  @Published var activeDownloads: [Download<DownloadMeta>] = []
  @Published var totalBytes: Int64 = 0
  @Published private var fileSizes: [URL: Int64] = [:]

  private var cancellables = [AnyCancellable]()
  private var sizeGeneration = 0
  
  var isEmpty: Bool { downloadedItems.isEmpty && activeDownloads.isEmpty }
  
  init(
    downloadsDatabase: DownloadedFilesDatabase<DownloadMeta>,
    downloadManager: DownloadManager<DownloadMeta>,
    fileMetadata: any FileMetadataReading,
    fileReveal: FileRevealAction
  ) {
    self.downloadsDatabase = downloadsDatabase
    self.downloadManager = downloadManager
    self.fileMetadata = fileMetadata
    self.fileReveal = fileReveal
  }
  
  func refresh() {
    let stored = downloadsDatabase.readData() ?? []
    var present: [DownloadedFileInfo<DownloadMeta>] = []
    for info in stored {
      let localURL = downloadsDatabase.localFileURL(for: info)
      if fileMetadata.fileExists(at: localURL) {
        present.append(info)
      } else {
        downloadsDatabase.remove(fileInfo: info)
      }
    }
    downloadedItems = present
    activeDownloads = Array(downloadManager.activeDownloads.values)
    cancellables.removeAll()
    recomputeTotalSize()
    
    for download in activeDownloads {
      download.objectWillChange
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in self?.objectWillChange.send() }
        .store(in: &cancellables)
    }
  }
  
  func delete(_ fileInfo: DownloadedFileInfo<DownloadMeta>) {
    guard let index = downloadedItems.firstIndex(where: { $0.originalURL == fileInfo.originalURL }) else { return }
    downloadsDatabase.remove(fileInfo: fileInfo)
    downloadedItems.remove(at: index)
    recomputeTotalSize()
  }

  func cancel(_ download: Download<DownloadMeta>) {
    downloadManager.removeDownload(for: download.url)
    activeDownloads.removeAll { $0.url == download.url }
    recomputeTotalSize()
  }

  func deleteDownloadedItem(at indexSet: IndexSet) {
    for index in indexSet {
      downloadsDatabase.remove(fileInfo: downloadedItems[index])
    }
    downloadedItems.remove(atOffsets: indexSet)
    recomputeTotalSize()
  }
  
  func deleteActiveDownload(at indexSet: IndexSet) {
    for index in indexSet {
      downloadManager.removeDownload(for: activeDownloads[index].url)
    }
    activeDownloads.remove(atOffsets: indexSet)
    recomputeTotalSize()
  }
  
  func toggle(download: Download<DownloadMeta>) {
    download.state == .inProgress ? download.pause() : download.resume()
  }

  func localFileURL(for fileInfo: DownloadedFileInfo<DownloadMeta>) -> URL {
    downloadsDatabase.localFileURL(for: fileInfo)
  }

  func byteSize(for url: URL) -> Int64? {
    fileSizes[url]
  }

  func revealInFinder(_ fileInfo: DownloadedFileInfo<DownloadMeta>) {
    fileReveal.reveal(localFileURL(for: fileInfo))
  }

  private func recomputeTotalSize() {
    sizeGeneration += 1
    let generation = sizeGeneration
    let urls = downloadedItems.map { downloadsDatabase.localFileURL(for: $0) }
    let fileMetadata = fileMetadata
    Task.detached(priority: .utility) {
      var sizes: [URL: Int64] = [:]
      for url in urls {
        sizes[url] = fileMetadata.byteSize(of: url)
      }
      let resolvedSizes = sizes
      let total = resolvedSizes.values.reduce(0, +)
      await MainActor.run { [weak self] in
        guard let self, self.sizeGeneration == generation else { return }
        self.fileSizes = resolvedSizes
        self.totalBytes = total
      }
    }
  }
}
