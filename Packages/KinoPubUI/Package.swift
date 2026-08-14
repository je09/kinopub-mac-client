// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
  name: "KinoPubUI",
  platforms: [.macOS(.v14)],
  products: [
    .library(
      name: "KinoPubUI",
      targets: ["KinoPubUI"]),
    .library(
      name: "KinoPubImagePipeline",
      targets: ["KinoPubImagePipeline"])
  ],
  targets: [
    .target(
      name: "KinoPubUI",
      resources: [
        .process("Media.xcassets")
      ]),
    .target(name: "KinoPubImagePipeline"),
    .testTarget(
      name: "KinoPubUITests",
      dependencies: ["KinoPubUI"]),
    .testTarget(
      name: "KinoPubImagePipelineTests",
      dependencies: ["KinoPubImagePipeline"])
  ],
  swiftLanguageModes: [.v6]
)
