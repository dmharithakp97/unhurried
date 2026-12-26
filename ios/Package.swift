// swift-tools-version: 6.0
// The speech logic on its own, so it can be tested without a Mac. The app itself is described in project.yml.
import PackageDescription

let package = Package(
    name: "SpeechCore",
    targets: [
        .target(name: "SpeechCore", path: "App/Speech", exclude: ["Recognisers.swift", "Core.swift", "OrtBridge.h", "OrtBridge.c"]),
        .testTarget(name: "SpeechCoreTests", dependencies: ["SpeechCore"], path: "Tests"),
    ],
    swiftLanguageModes: [.v5]
)
