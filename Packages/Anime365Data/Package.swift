// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Anime365Data",
  platforms: [.macOS(.v14)],
  products: [
    .library(name: "Anime365Data", targets: ["Anime365Data"])
  ],
  dependencies: [
    .package(path: "../Anime365Backend"),
    .package(path: "../KinoPubDomain")
  ],
  targets: [
    .target(
      name: "Anime365Data",
      dependencies: ["Anime365Backend", "KinoPubDomain"]),
    .testTarget(
      name: "Anime365DataTests",
      dependencies: ["Anime365Data", "Anime365Backend", "KinoPubDomain"])
  ],

  swiftLanguageModes: [.v6]
)
