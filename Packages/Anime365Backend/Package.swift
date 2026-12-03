// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Anime365Backend",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "Anime365Backend", targets: ["Anime365Backend"])
  ],
  targets: [
    .target(name: "Anime365Backend"),
    .testTarget(name: "Anime365BackendTests", dependencies: ["Anime365Backend"])
  ],

  swiftLanguageModes: [.v6]
)
