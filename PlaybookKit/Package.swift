// swift-tools-version:5.9
import PackageDescription

// Pure-Foundation core of the Playbooks app: the ledger model, sync patches,
// and the stats. No UIKit/SwiftUI, so `swift test` runs on macOS and Linux.
let package = Package(
    name: "PlaybookKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PlaybookKit", targets: ["PlaybookKit"]),
    ],
    targets: [
        .target(name: "PlaybookKit"),
        .testTarget(name: "PlaybookKitTests", dependencies: ["PlaybookKit"]),
    ]
)
