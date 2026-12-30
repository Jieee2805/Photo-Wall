// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "YohakuKit", platforms: [.macOS(.v26)],
  products: [.library(name: "EditorUI", targets: ["EditorUI"])],
  targets: [
    .target(name: "Core"),
    .target(name: "Composition", dependencies: ["Core"]),
    .target(name: "Media", dependencies: ["Core"]),
    .target(name: "Documents", dependencies: ["Core", "Media"]),
    .target(
      name: "Rendering", dependencies: ["Composition", "Media", "Core"],
      resources: [.copy("Studio.msl"), .copy("Grading.msl"), .copy("Stock")]),
    .target(name: "Export", dependencies: ["Composition", "Core", "Media", "Rendering"]),
    .target(
      name: "EditorUI",
      dependencies: ["Composition", "Core", "Media", "Documents", "Rendering", "Export"]),
  ])
