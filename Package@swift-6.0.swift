// swift-tools-version:6.0
// Swift 6 and later build with this manifest, in the Swift 6 language mode. Swift 5.9 and 5.10 use Package.swift, which
// is the same apart from the language mode: keep the two in step.

import PackageDescription

let package = Package(
    name: "EmfReader",
    products: [
        .library(name: "EmfReader", targets: ["EmfReader"]),
    ],
    dependencies: [
        .package(url: "https://github.com/hughbe/DataStream", from: "2.1.5"),
        .package(url: "https://github.com/hughbe/WindowsDataTypes", from: "1.2.3"),
        .package(url: "https://github.com/hughbe/WmfReader", from: "1.0.9"),
    ],
    targets: [
        .target(name: "EmfReader", dependencies: ["DataStream", "WindowsDataTypes", "WmfReader"]),
        .testTarget(name: "EmfReaderTests", dependencies: ["EmfReader"], resources: [.process("Resources")]),
    ],
    swiftLanguageModes: [.v6]
)
