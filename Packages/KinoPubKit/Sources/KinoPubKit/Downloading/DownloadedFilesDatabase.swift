//
//  DownloadedFilesDatabase.swift
//
//
//  Created by Kirill Kunst on 22.07.2023.
//

import Foundation
import KinoPubLogging
import OSLog

public protocol DownloadedFilesDataReading: Sendable {
  associatedtype Meta: Codable & Equatable & Sendable
  func readData() -> [DownloadedFileInfo<Meta>]?
}

public protocol DownloadedFilesDataWriting: Sendable {
  associatedtype Meta: Codable & Equatable & Sendable
  func writeData(_ files: [DownloadedFileInfo<Meta>])
  func save(fileInfo: DownloadedFileInfo<Meta>)
}

public final class DownloadedFilesDatabase<Meta: Codable & Equatable & Sendable>: DownloadedFilesDataReading, DownloadedFilesDataWriting, @unchecked Sendable {
  private let fileSaver: FileSaving?
  private let dataFileURL: URL?
  private var inMemoryFiles: [DownloadedFileInfo<Meta>]?

  /// File-backed production database.
  public init(fileSaver: FileSaving) {
    self.fileSaver = fileSaver
    self.dataFileURL = fileSaver.getDocumentsDirectoryURL(forFilename: "downloadedFiles.plist")
    self.inMemoryFiles = nil
  }

  /// Side-effect-free database for previews and feature tests. Supplying an in-memory file saver
  /// also makes local-file URL resolution independent of the host documents directory.
  public init(
    inMemoryFiles: [DownloadedFileInfo<Meta>] = [],
    fileLocation: FileSaving? = nil
  ) {
    self.fileSaver = fileLocation
    self.dataFileURL = nil
    self.inMemoryFiles = inMemoryFiles
  }

  public func localFileURL(for fileInfo: DownloadedFileInfo<Meta>) -> URL {
    fileSaver?.getDocumentsDirectoryURL(forFilename: fileInfo.localFilename)
      ?? URL(fileURLWithPath: "/in-memory", isDirectory: true)
        .appendingPathComponent(fileInfo.localFilename)
  }

  public func save(fileInfo: DownloadedFileInfo<Meta>) {
    var currentData = readData() ?? []
    currentData.append(fileInfo)
    writeData(currentData)
    Logger.kit.debug("[DOWNLOAD] save file info for: \(fileInfo.originalURL)")
  }

  public func readData() -> [DownloadedFileInfo<Meta>]? {
    if let inMemoryFiles {
      return inMemoryFiles.sorted(by: { $0.downloadDate > $1.downloadDate })
    }
    guard let dataFileURL,
          let data = try? Data(contentsOf: dataFileURL),
          let decodedData = try? PropertyListDecoder().decode([DownloadedFileInfo<Meta>].self, from: data)
    else {
      return nil
    }
    return decodedData.sorted(by: { $0.downloadDate > $1.downloadDate })
  }

  public func writeData(_ files: [DownloadedFileInfo<Meta>]) {
    if inMemoryFiles != nil {
      inMemoryFiles = files
      return
    }
    guard let dataFileURL, let data = try? PropertyListEncoder().encode(files) else { return }
    try? data.write(to: dataFileURL)
  }
  
  public func remove(fileInfo: DownloadedFileInfo<Meta>) {
    var currentData = readData() ?? []
    currentData.removeAll(where: { $0.originalURL == fileInfo.originalURL })
    writeData(currentData)
    // Delete the actual file on disk (was previously deleting the remote URL — a no-op).
    try? fileSaver?.removeFile(at: localFileURL(for: fileInfo))
    Logger.kit.debug("[DOWNLOAD] file data removed: \(fileInfo.originalURL)")
  }
}
