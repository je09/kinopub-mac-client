// swift-tools-version: 6.0

import PackageDescription

let package = Package(
  name: "KinoPubDomain",
  platforms: [.macOS(.v14)],
  products: [
    .library(name: "KinoPubDomain", targets: ["KinoPubDomain"])
  ],
  targets: [
    .target(name: "KinoPubDomain"),
    .testTarget(name: "KinoPubDomainTests", dependencies: ["KinoPubDomain"])
  ],
  swiftLanguageModes: [.v6]
)
