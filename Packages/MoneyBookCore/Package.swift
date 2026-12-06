// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MoneyBookCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "MoneyBookCore", targets: ["MoneyBookCore"]),
    ],
    targets: [
        .target(name: "MoneyBookCore"),
        .testTarget(name: "MoneyBookCoreTests", dependencies: ["MoneyBookCore"]),
    ]
)
