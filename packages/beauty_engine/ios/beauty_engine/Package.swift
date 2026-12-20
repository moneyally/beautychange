// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "beauty_engine",
  platforms: [
    // 설계서 16.0: iOS 18 이상.
    .iOS("18.0")
  ],
  products: [
    .library(name: "beauty-engine", targets: ["beauty_engine"])
  ],
  dependencies: [
    .package(name: "FlutterFramework", path: "../FlutterFramework")
  ],
  targets: [
    .target(
      name: "beauty_engine",
      dependencies: [
        .product(name: "FlutterFramework", package: "FlutterFramework")
      ]
    )
  ]
)
