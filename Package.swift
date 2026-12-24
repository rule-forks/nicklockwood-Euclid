// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "nicklockwood-euclid",
    platforms: [
        .macOS(.v27),
        .iOS(.v27),
        .tvOS(.v27),
        .watchOS(.v27),
        .visionOS(.v27),
    ],
    products: [
        .library(name: "Euclid", targets: ["Euclid"])
    ],
    dependencies: [
        .package(url: "https://github.com/rule-codes/iec-61966-2-1", branch: "main"),
        .package(url: "https://github.com/rule-codes/trigonometry", branch: "main"),
        .package(url: "https://github.com/rule-codes/vector", branch: "main"),
    ],
    targets: [
        .target(
            name: "Euclid",
            dependencies: [
                .product(name: "IEC 61966-2-1", package: "iec-61966-2-1"),
                .product(name: "Trigonometry", package: "trigonometry"),
                .product(name: "Vector", package: "vector"),
            ],
            path: "Sources",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "EuclidTests",
            dependencies: [
                .target(name: "Euclid")
            ],
            path: "Tests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)

// The original's sources are unchanged and import too little for member import visibility on Apple platforms:
// the steps that replace them add it and the rest of the canonical settings.
for target in package.targets where ![.system, .binary, .plugin, .macro, .test].contains(target.type) {
    target.swiftSettings =
        (target.swiftSettings ?? []) + [
            .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            .enableUpcomingFeature("InferIsolatedConformances"),
            .enableExperimentalFeature("Lifetimes"),
        ]
}
