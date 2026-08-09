//
//  DownloadManager.swift
//
//
//  Created by Kirill Kunst on 22.07.2023.
//

import Foundation
import OSLog
import KinoPubLogging

public protocol DownloadManaging {
  associatedtype Meta: Codable & Equatable

  var session: URLSession { get }
  func startDownload(url: URL, withMetadata metadata: Meta) -> Download<Meta>
  func removeDownload(for url: URL)
  func completeDownload(_ url: URL)
}

/// Lets a download's metadata supply a human-readable base filename (no extension), so saved files
/// read like "Бесстыжие S10E1 (480p).mp4" in the Files app instead of an opaque CDN hash.
public protocol DownloadFileNaming {
  var downloadFileBaseName: String? { get }
}

public class DownloadManager<Meta: Codable & Equatable>: NSObject, URLSessionDownloadDelegate, DownloadManaging {
  @Published public var activeDownloads: [URL: Download<Meta>] = [:]
  private let fileSaver: FileSaving
  private let database: DownloadedFilesDatabase<Meta>
  private let controlDatabase: DownloadsControlDatabase<Meta>?
  private let injectedSessionConfiguration: URLSessionConfiguration?

  /// Completion handler stored by the app delegate when the system relaunches the app to finish
  /// background URLSession events. Invoked once the session reports it finished delivering events.
  public var backgroundCompletionHandler: (() -> Void)?

  /// Invoked on the main thread when a download finishes successfully. The app uses this to post a
  /// local notification and to advance season-download groups. Kept generic so KinoPubKit stays
  /// UI- and platform-agnostic.
  public var onDownloadFinished: ((_ url: URL, _ metadata: Meta) -> Void)?

  /// Invoked on the main thread when a download fails with an error.
  public var onDownloadFailed: ((_ url: URL, _ metadata: Meta, _ error: Error) -> Void)?

  public init(
    fileSaver: FileSaving,
    database: DownloadedFilesDatabase<Meta>,
    controlDatabase: DownloadsControlDatabase<Meta>? = nil,
    sessionConfiguration: URLSessionConfiguration? = nil
  ) {
    self.fileSaver = fileSaver
    self.database = database
    self.controlDatabase = controlDatabase
    self.injectedSessionConfiguration = sessionConfiguration
    super.init()
    restoreDownloads()
  }

  lazy public var session: URLSession = {
    let config: URLSessionConfiguration
    if let injectedSessionConfiguration {
      // Tests/previews inject an ephemeral configuration whose URLProtocol rejects every request.
      // Copy it so this manager cannot mutate configuration shared by another fixture.
      config = (injectedSessionConfiguration.copy() as? URLSessionConfiguration)
        ?? injectedSessionConfiguration
    } else {
      let identifier = "com.kinopub.backgroundDownloadSession"
      config = URLSessionConfiguration.background(withIdentifier: identifier)
      // Without this the system treats background transfers as discretionary and may defer them
      // indefinitely (downloads appear stuck / never start, especially in the simulator).
      config.isDiscretionary = false
      config.sessionSendsLaunchEvents = true
      config.allowsCellularAccess = true
    }
    // All manager/download state is observed and mutated by the macOS UI on the main thread. A main
    // delegate queue prevents URLSession callbacks racing `activeDownloads` and @Published values.
    return URLSession(configuration: config, delegate: self, delegateQueue: OperationQueue.main)
  }()

  public func startDownload(url: URL, withMetadata metadata: Meta) -> Download<Meta> {
    let download = Download(url: url, metadata: metadata, manager: self)
    observeStateChanges(of: download)
    download.resume()
    activeDownloads[url] = download
    persist(download)
    return download
  }

  public func removeDownload(for url: URL) {
    guard let download = activeDownloads[url] else {
      return
    }

    // Detach persistence before cancellation: URLSession may deliver resume data later, and that
    // callback must not recreate the control record we are explicitly deleting.
    download.onStateChange = nil
    download.pause()
    activeDownloads[url] = nil
    controlDatabase?.remove(url: url)
  }

  public func completeDownload(_ url: URL) {
    // Delegate callbacks arrive on a background queue; `activeDownloads` is @Published and drives
    // the UI, so its mutations must land on the main thread.
    onMain { self.activeDownloads[url] = nil }
    controlDatabase?.remove(url: url)
  }

  /// Runs `work` synchronously if already on the main thread (keeps unit-test assertions simple),
  /// otherwise hops to the main queue.
  private func onMain(_ work: @escaping () -> Void) {
    if Thread.isMainThread {
      work()
    } else {
      DispatchQueue.main.async(execute: work)
    }
  }

  /// Rebuilds `activeDownloads` from persisted control info as paused `Download` objects so the user
  /// can resume them after relaunching the app. Resume data may be `nil`, which is handled gracefully.
  public func restoreDownloads() {
    guard let stored = controlDatabase?.readData(), !stored.isEmpty else { return }
    for info in stored {
      let download = Download(url: info.originalURL,
                              metadata: info.metadata,
                              manager: self,
                              resumeData: info.resumeData,
                              progress: info.progress)
      observeStateChanges(of: download)
      activeDownloads[info.originalURL] = download
      Logger.kit.debug("[DOWNLOAD] restored paused download for: \(info.originalURL)")
    }
  }

  // MARK: - Persistence helpers

  private func observeStateChanges(of download: Download<Meta>) {
    download.onStateChange = { [weak self] download in
      self?.persist(download)
    }
  }

  private func persist(_ download: Download<Meta>) {
    let info = DownloadControlInfo(originalURL: download.url,
                                   resumeData: download.resumeData,
                                   progress: download.progress,
                                   metadata: download.metadata)
    controlDatabase?.save(controlInfo: info)
  }

  // MARK: URLSessionDownloadDelegate methods

  public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
    guard let sourceURL = downloadTask.originalRequest?.url, let download = activeDownloads[sourceURL] else { return }
    Logger.kit.debug("[DOWNLOAD] Download finished: \(location)")

    // URLSession reports an HTTP error (403 / expired signature / etc.) as a successful "finish" and
    // hands us the tiny error body. Saving it produced broken ~160-byte "videos", so reject anything
    // that isn't a 2xx response or is implausibly small for media.
    if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
      Logger.kit.error("[DOWNLOAD] HTTP \(http.statusCode) for \(sourceURL) — discarding error body")
      try? FileManager.default.removeItem(at: location)
      let error = NSError(domain: "KinoPubDownload", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "Download failed with HTTP \(http.statusCode)"])
      let metadata = download.metadata
      onMain { self.onDownloadFailed?(sourceURL, metadata, error) }
      completeDownload(sourceURL)
      return
    }
    // Only reject when we can actually read a (small) size — a real video is many MB, so anything
    // under ~100 KB is an error page. If the file's attributes can't be read, fall through and let
    // the file saver handle it (keeps this mockable in tests).
    if let attrs = try? FileManager.default.attributesOfItem(atPath: location.path),
       let fileSize = attrs[.size] as? Int64, fileSize < 100_000 {
      Logger.kit.error("[DOWNLOAD] file too small (\(fileSize) bytes) for \(sourceURL) — likely an error page, discarding")
      try? FileManager.default.removeItem(at: location)
      let error = NSError(domain: "KinoPubDownload", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "The server returned an invalid media file."])
      let metadata = download.metadata
      onMain { self.onDownloadFailed?(sourceURL, metadata, error) }
      completeDownload(sourceURL)
      return
    }

    // Prefer a human-readable filename (keeps the source extension); fall back to the URL's last path
    // component. This is what shows in the Files app.
    let filename: String = {
      let ext = sourceURL.pathExtension
      if let base = (download.metadata as? DownloadFileNaming)?.downloadFileBaseName, !base.isEmpty {
        return ext.isEmpty ? base : "\(base).\(ext)"
      }
      return sourceURL.lastPathComponent
    }()
    let destinationURL = fileSaver.getDocumentsDirectoryURL(forFilename: filename)

    do {
      try fileSaver.saveFile(from: location, to: destinationURL)
      Logger.kit.info("[DOWNLOAD] File: \(location) moved to documents folder as \(filename)")

      let fileInfo = DownloadedFileInfo(originalURL: sourceURL, localFilename: filename, downloadDate: Date(), metadata: download.metadata)
      database.save(fileInfo: fileInfo)
    } catch {
      Logger.kit.error("[DOWNLOAD] Error during moving file: \(error)")
      let metadata = download.metadata
      onMain { self.onDownloadFailed?(sourceURL, metadata, error) }
      completeDownload(sourceURL)
      return
    }

    let metadata = download.metadata
    onMain { self.onDownloadFinished?(sourceURL, metadata) }
    completeDownload(sourceURL)
  }

  public func urlSession(_ session: URLSession,
                         downloadTask: URLSessionDownloadTask,
                         didWriteData bytesWritten: Int64,
                         totalBytesWritten: Int64,
                         totalBytesExpectedToWrite: Int64) {
    if totalBytesExpectedToWrite > 0, let download = activeDownloads[downloadTask.originalRequest?.url ?? URL(fileURLWithPath: "")] {
      let progress = Float(totalBytesWritten) / Float(totalBytesExpectedToWrite)
      Logger.kit.debug("[DOWNLOAD] progress for download: \(download.url), value: \(progress)")
      // Persist a progress checkpoint (throttled to whole-percent steps) so a partially
      // completed download survives a relaunch without writing the plist on every callback.
      let shouldCheckpoint = Int(progress * 100) != Int(download.progress * 100)
      DispatchQueue.main.async {
        download.updateProgress(progress)
        download.updateTransfer(bytesWritten: totalBytesWritten, totalBytes: totalBytesExpectedToWrite)
        if shouldCheckpoint {
          self.persist(download)
        }
      }
    }
  }

  public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    if let error = error, let url = task.originalRequest?.url {
      Logger.kit.debug("[DOWNLOAD] Download error for \(url): \(error)")
      // Cancellation is used by `pause()` and `removeDownload()`. The resume-data callback owns the
      // paused-state persistence; removing the control row here loses resumable downloads.
      if (error as NSError).code == NSURLErrorCancelled { return }
      if let metadata = activeDownloads[url]?.metadata {
        onMain { self.onDownloadFailed?(url, metadata, error) }
      }
      completeDownload(url)
    }
  }

  public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    Logger.kit.debug("[DOWNLOAD] background session finished events")
    DispatchQueue.main.async {
      let handler = self.backgroundCompletionHandler
      self.backgroundCompletionHandler = nil
      handler?()
    }
  }
}
