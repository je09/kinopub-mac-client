// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "PTVLogging",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(
            name: "PTVLogging",
            targets: ["PTVLogging"])
    ],
    targets: [
        .target(
            name: "PTVLogging"),
        .testTarget(
            name: "PTVLoggingTests",
            dependencies: ["PTVLogging"])
    ],
    swiftLanguageModes: [.v6]
)
