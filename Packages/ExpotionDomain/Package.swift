// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ExpotionDomain",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "ExpotionDomain", targets: ["ExpotionDomain"])],
    targets: [
        .target(name: "ExpotionDomain"),
        .testTarget(name: "ExpotionDomainTests", dependencies: ["ExpotionDomain"])
    ]
)
