//
//  DownloadControlInfo.swift
//
//

import Foundation

/// An in-progress or paused download, persisted and restored across app launches.
public struct DownloadControlInfo<Meta: Codable & Equatable & Sendable>: Codable {
  public let originalURL: URL
  public let resumeData: Data?
  public let progress: Float
  public let metadata: Meta

  public init(originalURL: URL, resumeData: Data?, progress: Float, metadata: Meta) {
    self.originalURL = originalURL
    self.resumeData = resumeData
    self.progress = progress
    self.metadata = metadata
  }
}

extension DownloadControlInfo: Equatable {}
