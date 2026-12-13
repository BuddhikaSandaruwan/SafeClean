// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SafeClean",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SafeClean", targets: ["SafeClean"]),
        .executable(name: "SafeCleanReport", targets: ["SafeCleanReport"]),
    ],
    targets: [
        // Scanning, explanations and the guarded delete logic. No UI.
        .target(name: "SafeCleanCore"),
        // The macOS app (SwiftUI).
        .executableTarget(name: "SafeClean", dependencies: ["SafeCleanCore"]),
        // Command-line dry run: prints what the app would find. Never deletes.
        .executableTarget(name: "SafeCleanReport", dependencies: ["SafeCleanCore"]),
        .testTarget(name: "SafeCleanCoreTests", dependencies: ["SafeCleanCore"]),
    ]
)
