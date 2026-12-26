// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "StrawMoneyBook2",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [
        .library(name: "StrawCore", targets: ["StrawCore"]),
        .library(name: "StrawOCR", targets: ["StrawOCR"]),
    ],
    targets: [
        // Pure logic: no UIKit / SwiftUI / database imports.
        .target(name: "StrawCore", path: "Sources/StrawCore"),
        .testTarget(
            name: "StrawCoreTests",
            dependencies: ["StrawCore"],
            path: "Tests/StrawCoreTests",
            exclude: ["Fixtures"]
        ),
        // General on-device OCR with Apple Vision; the app does not link it.
        .target(name: "StrawOCR", path: "Sources/StrawOCR"),
        .testTarget(name: "StrawOCRTests", dependencies: ["StrawOCR"], path: "Tests/StrawOCRTests"),
    ]
)
