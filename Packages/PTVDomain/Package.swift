// swift-tools-version: 6.0

import PackageDescription

let package = Package(
  name: "PTVDomain",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "PTVDomain", targets: ["PTVDomain"])
  ],
  targets: [
    .target(name: "PTVDomain"),
    .testTarget(name: "PTVDomainTests", dependencies: ["PTVDomain"])
  ],
  swiftLanguageModes: [.v6]
)
