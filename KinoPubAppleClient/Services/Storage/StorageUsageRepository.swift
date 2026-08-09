//
//  StorageUsageRepository.swift
//  KinoPubAppleClient
//
//  Actor-owned filesystem accounting for download and cache storage.
//

import Foundation

nonisolated struct StorageUsage: Equatable, Sendable {
  let total: Int64
  let downloads: Int64
  let imageCache: Int64
  let epg: Int64

  var other: Int64 { max(0, total - downloads - imageCache - epg) }
  var isEmpty: Bool { total == 0 && downloads == 0 && imageCache == 0 && epg == 0 }

  static let empty = StorageUsage(total: 0, downloads: 0, imageCache: 0, epg: 0)
}

actor StorageUsageRepository {
  private let fileMetadata: any FileMetadataReading
  private let imageCache: ImageCacheActions
  private let epgService: any EPGService

  init(
    fileMetadata: any FileMetadataReading,
    imageCache: ImageCacheActions,
    epgService: any EPGService
  ) {
    self.fileMetadata = fileMetadata
    self.imageCache = imageCache
    self.epgService = epgService
  }

  func usage(downloadURLs: [URL]) -> StorageUsage {
    let total = fileMetadata.appStorageRoots().reduce(Int64(0)) {
      $0 + fileMetadata.byteSize(of: $1)
    }
    let downloads = downloadURLs.reduce(Int64(0)) {
      $0 + fileMetadata.byteSize(of: $1)
    }
    return StorageUsage(
      total: total,
      downloads: downloads,
      imageCache: Int64(imageCache.diskUsageBytes()),
      epg: EPGServiceImpl.diskUsageBytes())
  }

  func byteSize(of url: URL) -> Int64 {
    fileMetadata.byteSize(of: url)
  }

  func clearImageCache() -> Int64 {
    let before = Int64(imageCache.diskUsageBytes())
    imageCache.clear()
    return before
  }

  func clearEPGCache() async -> Int64 {
    let before = EPGServiceImpl.diskUsageBytes()
    await epgService.clearCache()
    return before
  }
}
