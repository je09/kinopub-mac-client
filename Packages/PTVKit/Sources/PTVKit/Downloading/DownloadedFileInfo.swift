//
//  DownloadedFileInfo.swift
//
//

import Foundation

/// One downloaded file; `Meta` holds the caller's custom payload.
public struct DownloadedFileInfo<Meta: Codable & Equatable & Sendable>: Codable {
  public let originalURL: URL
  public let localFilename: String
  public let downloadDate: Date
  public let metadata: Meta
}

extension DownloadedFileInfo: Equatable {}
