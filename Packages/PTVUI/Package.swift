// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
  name: "PTVUI",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(
      name: "PTVUI",
      targets: ["PTVUI"]),
    .library(
      name: "PTVImagePipeline",
      targets: ["PTVImagePipeline"])
  ],
  targets: [
    .target(
      name: "PTVUI",
      resources: [
        .process("Media.xcassets")
      ]),
    .target(name: "PTVImagePipeline"),
    .testTarget(
      name: "PTVUITests",
      dependencies: ["PTVUI"]),
    .testTarget(
      name: "PTVImagePipelineTests",
      dependencies: ["PTVImagePipeline"])
  ],
  swiftLanguageModes: [.v6]
)
