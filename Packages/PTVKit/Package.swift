// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
  name: "PTVKit",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(
      name: "PTVKit",
      targets: ["PTVKit"])
  ],
  dependencies: [
    .package(name: "PTVLogging", path: "../PTVLogging")
  ],
  targets: [
    .target(
      name: "PTVKit",
      dependencies: [
        .product(name: "PTVLogging", package: "PTVLogging")
      ]),
      .testTarget(
        name: "PTVKitTests",
        dependencies: ["PTVKit"])
  ],
  swiftLanguageModes: [.v6]
)
