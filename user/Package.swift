// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "user",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    dependencies: [
        .package(url: "https://github.com/rule-forks/nicklockwood-Euclid", branch: "main"),
        .package(path: "second"),
    ],
    targets: [
        .testTarget(name: "UserTests", dependencies: [
            .product(name: "Euclid", package: "nicklockwood-Euclid"),
            .product(name: "Second", package: "second"),
        ])
    ]
)
