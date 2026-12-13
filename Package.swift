// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "M785Control", defaultLocalization: "ja", platforms: [.macOS(.v14)],
    products: [.library(name: "M785Core", targets: ["M785Core"]), .library(name: "M785Input", targets: ["M785Input"]), .executable(name: "M785Control", targets: ["M785App"])],
    targets: [.target(name: "M785Core", resources: [.process("Resources")]),
              .target(name: "M785NativeHID", linkerSettings: [.linkedFramework("IOKit")]),
              .target(name: "M785Input", dependencies: ["M785Core", "M785NativeHID"]),
              .executableTarget(name: "M785App", dependencies: ["M785Core", "M785Input"]),
              .testTarget(name: "M785CoreTests", dependencies: ["M785Core"]), .testTarget(name: "M785InputTests", dependencies: ["M785Core", "M785Input"]),
              .testTarget(name: "M785AppTests", dependencies: ["M785Core", "M785Input", "M785App"])],
    swiftLanguageModes: [.v6]
)
