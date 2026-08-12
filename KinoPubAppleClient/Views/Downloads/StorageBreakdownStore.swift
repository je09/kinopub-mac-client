//
//  StorageBreakdownStore.swift
//  KinoPubAppleClient
//
//  Feature state and a narrow side-effect boundary for storage accounting/cleanup.
//

import Foundation
import KinoPubUI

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
  private var operationTask: Task<Void, Never>?

  init(service: StorageUsageService) {
    self.service = service
  }

  func load() {
    guard !isBusy else { return }
    isBusy = true
    operationTask = Task { @MainActor [weak self] in
      guard let self else { return }
      let usage = await service.load()
      guard !Task.isCancelled else { return }
      self.usage = usage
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
    operationTask = Task { @MainActor [weak self] in
      guard let self else { return }
      let freed = await operation()
      guard !Task.isCancelled else { return }
      toast =
        freed > 0
        ? .success(String.localizedStringWithFormat("Freed %@".localized, format(freed)))
        : .info("Nothing to clear".localized)
      usage = await service.load()
      isBusy = false
    }
  }

  func format(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file))
  }

  isolated deinit {
    operationTask?.cancel()
  }
}
