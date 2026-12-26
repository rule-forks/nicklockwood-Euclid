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
        .package(url: "https://github.com/rule-codes/3d-systems-stl", branch: "main"),
        .package(url: "https://github.com/rule-codes/bounding", branch: "main"),
        .package(url: "https://github.com/rule-codes/byte", branch: "main"),
        .package(url: "https://github.com/rule-codes/direction", branch: "main"),
        .package(url: "https://github.com/rule-codes/geometry", branch: "main", traits: ["Affine"]),
        .package(url: "https://github.com/rule-codes/geomview", branch: "main"),
        .package(url: "https://github.com/rule-codes/hull", branch: "main", traits: ["Mesh"]),
        .package(url: "https://github.com/rule-codes/iec-61966-2-1", branch: "main"),
        .package(url: "https://github.com/rule-codes/index", branch: "main"),
        .package(url: "https://github.com/rule-codes/magnitude", branch: "main"),
        .package(url: "https://github.com/rule-codes/mesh", branch: "main", traits: ["Solid"]),
        .package(url: "https://github.com/rule-codes/ordinal", branch: "main"),
        .package(url: "https://github.com/rule-codes/plane", branch: "main"),
        .package(url: "https://github.com/rule-codes/point", branch: "main"),
        .package(url: "https://github.com/rule-codes/polygon", branch: "main"),
        .package(url: "https://github.com/rule-codes/scale", branch: "main"),
        .package(url: "https://github.com/rule-codes/stanford-ply", branch: "main"),
        .package(url: "https://github.com/rule-codes/trigonometry", branch: "main"),
        .package(url: "https://github.com/rule-codes/vector", branch: "main"),
        .package(url: "https://github.com/rule-codes/wavefront-mtl", branch: "main"),
        .package(url: "https://github.com/rule-codes/wavefront-obj", branch: "main"),
    ],
    targets: [
        .target(
            name: "Euclid",
            dependencies: [
                .product(name: "3D Systems STL", package: "3d-systems-stl"),
                .product(name: "Bounding", package: "bounding"),
                .product(name: "Byte", package: "byte"),
                .product(name: "Direction", package: "direction"),
                .product(name: "Geometry", package: "geometry"),
                .product(name: "Geomview OFF", package: "geomview"),
                .product(name: "Hull", package: "hull"),
                .product(name: "IEC 61966-2-1", package: "iec-61966-2-1"),
                .product(name: "Index", package: "index"),
                .product(name: "Magnitude", package: "magnitude"),
                .product(name: "Mesh", package: "mesh"),
                .product(name: "Mesh Solid", package: "mesh"),
                .product(name: "Ordinal", package: "ordinal"),
                .product(name: "Plane", package: "plane"),
                .product(name: "Point", package: "point"),
                .product(name: "Polygon", package: "polygon"),
                .product(name: "Scale", package: "scale"),
                .product(name: "Stanford PLY", package: "stanford-ply"),
                .product(name: "Trigonometry", package: "trigonometry"),
                .product(name: "Vector", package: "vector"),
                .product(name: "Wavefront MTL", package: "wavefront-mtl"),
                .product(name: "Wavefront OBJ", package: "wavefront-obj"),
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
            exclude: ["Same Input"],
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
