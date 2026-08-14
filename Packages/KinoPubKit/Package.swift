// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
  name: "KinoPubKit",
  platforms: [.macOS(.v14)],
  products: [
    .library(
      name: "KinoPubKit",
      targets: ["KinoPubKit"])
  ],
  dependencies: [
    .package(name: "KinoPubLogging", path: "../KinoPubLogging")
  ],
  targets: [
    .target(
      name: "KinoPubKit",
      dependencies: [
        .product(name: "KinoPubLogging", package: "KinoPubLogging")
      ]),
      .testTarget(
        name: "KinoPubKitTests",
        dependencies: ["KinoPubKit"])
  ],
  swiftLanguageModes: [.v6]
)
