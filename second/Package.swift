// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "second",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    products: [.library(name: "Second", targets: ["Second"])],
    dependencies: [.package(url: "https://github.com/nicklockwood/Euclid.git", from: "0.10.16")],
    targets: [.target(name: "Second", dependencies: [.product(name: "Euclid", package: "Euclid")])]
)
