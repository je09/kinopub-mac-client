//
//  StorageBreakdownStore.swift
//  KinoPubAppleClient
//
//  Feature state and a narrow side-effect boundary for storage accounting/cleanup.
//

import Foundation
import KinoPubUI

struct StorageUsage: Equatable {
  let total: Int64
  let downloads: Int64
  let imageCache: Int64
  let epg: Int64

  var other: Int64 { max(0, total - downloads - imageCache - epg) }
  var isEmpty: Bool { total == 0 && downloads == 0 && imageCache == 0 && epg == 0 }

  static let empty = StorageUsage(total: 0, downloads: 0, imageCache: 0, epg: 0)
}

struct StorageUsageService {
  let load: () async -> StorageUsage
  let clearImageCache: () async -> Int64
  let clearEPGCache: () async -> Int64

  static let inMemory = StorageUsageService(
    load: { .empty },
    clearImageCache: { 0 },
    clearEPGCache: { 0 })
}

@MainActor
final class StorageBreakdownStore: ObservableObject {
  @Published private(set) var usage: StorageUsage?
  @Published private(set) var isBusy = false
  @Published var toast: ToastMessage?

  private let service: StorageUsageService

  init(service: StorageUsageService) {
    self.service = service
  }

  func load() {
    guard !isBusy else { return }
    isBusy = true
    Task {
      usage = await service.load()
      isBusy = false
    }
  }

  func clearImageCache() {
    clear(using: service.clearImageCache)
  }

  func clearEPGCache() {
    clear(using: service.clearEPGCache)
  }

  private func clear(using operation: @escaping () async -> Int64) {
    guard !isBusy else { return }
    isBusy = true
    Task {
      let freed = await operation()
      toast =
        freed > 0
        ? .success(String(format: "Freed %@".localized, format(freed)))
        : .info("Nothing to clear".localized)
      usage = await service.load()
      isBusy = false
    }
  }

  func format(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
  }
}
