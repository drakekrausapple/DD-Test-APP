// swift-tools-version: 5.9
//
// DashProfitCore contains every piece of DashProfit that does not need an
// Apple-only framework: the profitability engine, the OCR text parser, restaurant
// learning, duplicate detection, notification planning and statistics.
// It builds and tests on macOS, iOS and Linux.

import PackageDescription

let package = Package(
    name: "DashProfitCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "DashProfitCore", targets: ["DashProfitCore"]),
        .executable(name: "dashprofit-cli", targets: ["DashProfitCLI"]),
    ],
    targets: [
        .target(name: "DashProfitCore"),
        .executableTarget(name: "DashProfitCLI", dependencies: ["DashProfitCore"]),
        .testTarget(name: "DashProfitCoreTests", dependencies: ["DashProfitCore"]),
    ]
)
