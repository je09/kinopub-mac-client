// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
  name: "KinoPubBackend",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(
      name: "KinoPubBackend",
      targets: ["KinoPubBackend"])
  ],
  dependencies: [
    .package(name: "PTVLogging", path: "../PTVLogging")
  ],
  targets: [
    .target(
      name: "KinoPubBackend",
      dependencies: [
        .product(name: "PTVLogging", package: "PTVLogging")
      ]),
    .testTarget(
      name: "KinoPubBackendTests",
      dependencies: ["KinoPubBackend"])
  ],
  swiftLanguageModes: [.v6]
)
