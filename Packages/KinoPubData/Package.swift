// swift-tools-version: 6.0

import PackageDescription

let package = Package(
  name: "KinoPubData",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "KinoPubData", targets: ["KinoPubData"])
  ],
  dependencies: [
    .package(name: "PTVDomain", path: "../PTVDomain"),
    .package(name: "KinoPubBackend", path: "../KinoPubBackend")
  ],
  targets: [
    .target(
      name: "KinoPubData",
      dependencies: ["PTVDomain", "KinoPubBackend"]
    ),
    .testTarget(
      name: "KinoPubDataTests",
      dependencies: ["KinoPubData", "PTVDomain", "KinoPubBackend"]
    )
  ],
  swiftLanguageModes: [.v6]
)
