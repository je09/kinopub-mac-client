//
//  DownloadManagerTests.swift
//
//
//  Created by Kirill Kunst on 22.07.2023.
//

import Combine
import Foundation
import XCTest
@testable import KinoPubKit

/// Simple Codable & Equatable metadata used across the KinoPubKit download tests.
struct TestMeta: Codable, Equatable {
  var title: String
}

class DownloadManagerTests: XCTestCase {

  // MARK: - Test Variables

  var downloadManager: DownloadManager<TestMeta>!
  var fileSaverMock: FileSaverMock!
  let metadata = TestMeta(title: "test")

  // MARK: - Test Setup

  override func setUp() {
    super.setUp()

    fileSaverMock = FileSaverMock()
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [SuspendedURLProtocol.self]
    downloadManager = DownloadManager(
      fileSaver: fileSaverMock,
      database: DownloadedFilesDatabase(fileSaver: fileSaverMock),
      sessionConfiguration: configuration)
  }

  override func tearDown() {
    downloadManager.session.invalidateAndCancel()
    downloadManager = nil
    fileSaverMock = nil
    super.tearDown()
  }

  // MARK: - Test Methods

  func testStartDownload() {
    let url = URL(string: "http://example.com/testfile.txt")!

    let download = downloadManager.startDownload(url: url, withMetadata: metadata)

    XCTAssertEqual(download.metadata, metadata)
    XCTAssertNotNil(downloadManager.activeDownloads[url])
  }

  func testRemoveDownload() {
    let url = URL(string: "http://example.com/testfile.txt")!
    _ = downloadManager.startDownload(url: url, withMetadata: metadata)

    downloadManager.removeDownload(for: url)

    XCTAssertNil(downloadManager.activeDownloads[url])
  }

  func testCompleteDownload() {
    let url = URL(string: "http://example.com/testfile.txt")!
    _ = downloadManager.startDownload(url: url, withMetadata: metadata)

    downloadManager.completeDownload(url)

    XCTAssertNil(downloadManager.activeDownloads[url])
  }

  func testDidFinishDownloadingTo_Success() {
    let url = URL(string: "http://example.com/testfile.txt")!
    let locationURL = URL(fileURLWithPath: "/path/to/temporary/location.txt")
    let (_, downloadTask) = makeTrackedDownload(url: url)

    downloadManager.urlSession(
      downloadManager.session,
      downloadTask: downloadTask,
      didFinishDownloadingTo: locationURL)

    XCTAssertTrue(fileSaverMock.didSaveFileCalled)
    XCTAssertEqual(fileSaverMock.savedFileSourceURL, locationURL)
    XCTAssertEqual(
      fileSaverMock.savedFileDestinationURL,
      fileSaverMock.getDocumentsDirectoryURL(forFilename: "testfile.txt"))
    XCTAssertNil(downloadManager.activeDownloads[url])
  }

  func testDidWriteData_UpdatesProgress() {
    let url = URL(string: "http://example.com/testfile.txt")!
    let (download, downloadTask) = makeTrackedDownload(url: url)

    let expectation = expectation(description: "progress updated")
    let cancellable = download.$progress
      .dropFirst()
      .sink { progress in
        if progress == 0.5 {
          expectation.fulfill()
        }
      }

    downloadManager.urlSession(
      downloadManager.session,
      downloadTask: downloadTask,
      didWriteData: 1024,
      totalBytesWritten: 1024,
      totalBytesExpectedToWrite: 2048)

    wait(for: [expectation], timeout: 1.0)
    XCTAssertEqual(download.progress, 0.5)
    cancellable.cancel()
  }

  private func makeTrackedDownload(
    url: URL
  ) -> (Download<TestMeta>, URLSessionDownloadTask) {
    let download = Download(url: url, metadata: metadata, manager: downloadManager)
    let task = downloadManager.session.downloadTask(with: url)
    download.task = task
    downloadManager.activeDownloads[url] = download
    return (download, task)
  }
}

/// Keeps test tasks local and pending until teardown; no test can reach the network or race a
/// delegate failure against its assertions.
final class SuspendedURLProtocol: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {}
  override func stopLoading() {}
}
