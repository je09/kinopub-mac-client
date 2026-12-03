//
//  CachedAsyncImage.swift
//
//
//  A drop-in replacement for SwiftUI's AsyncImage that loads through ImageCache
//  (memory + disk with a 6-month expiry) instead of hitting the network every time.
//

import SwiftUI
#if canImport(AppKit)
import AppKit
public typealias KinoPlatformImage = NSImage
#else
import UIKit
public typealias KinoPlatformImage = UIImage
#endif

/// Injectable image boundary. The environment defaults to a disabled loader so previews and tests
/// cannot silently contact production hosts; the app bootstrap explicitly installs a loader.
public protocol KinoImageLoading: Sendable {
  @MainActor func cachedImage(for url: URL) -> KinoPlatformImage?
  @MainActor func image(for url: URL) async -> KinoPlatformImage?
}

public struct DisabledImageLoader: KinoImageLoading {
  public init() {}
  public func cachedImage(for url: URL) -> KinoPlatformImage? { nil }
  public func image(for url: URL) async -> KinoPlatformImage? { nil }
}

private struct KinoImageLoaderKey: EnvironmentKey {
  static let defaultValue: any KinoImageLoading = DisabledImageLoader()
}

public extension EnvironmentValues {
  var kinoImageLoader: any KinoImageLoading {
    get { self[KinoImageLoaderKey.self] }
    set { self[KinoImageLoaderKey.self] = newValue }
  }
}

public struct CachedAsyncImage<Content: View, Placeholder: View>: View {

  private let url: URL?
  private let content: (Image) -> Content
  private let placeholder: () -> Placeholder

  @Environment(\.kinoImageLoader) private var imageLoader
  @State private var image: Image?
  @State private var imageURL: URL?

  public init(url: URL?,
              @ViewBuilder content: @escaping (Image) -> Content,
              @ViewBuilder placeholder: @escaping () -> Placeholder) {
    self.url = url
    self.content = content
    self.placeholder = placeholder
  }

  public var body: some View {
    Group {
      if imageURL == url, let image {
        content(image)
      } else {
        placeholder()
      }
    }
    .task(id: url) {
      await load()
    }
  }

  @MainActor
  private func load() async {
    guard let url else {
      image = nil
      imageURL = nil
      return
    }
    guard imageURL != url || image == nil else { return }
    image = nil
    imageURL = nil

    if let cached = imageLoader.cachedImage(for: url) {
      guard !Task.isCancelled else { return }
      imageURL = url
      image = Image(platformImage: cached)
      return
    }
    if let loaded = await imageLoader.image(for: url), !Task.isCancelled {
      imageURL = url
      image = Image(platformImage: loaded)
    }
  }
}

extension Image {
  init(platformImage: KinoPlatformImage) {
#if canImport(AppKit)
    self.init(nsImage: platformImage)
#else
    self.init(uiImage: platformImage)
#endif
  }
}
