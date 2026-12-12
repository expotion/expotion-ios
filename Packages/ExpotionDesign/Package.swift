// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ExpotionDesign",
    platforms: [.iOS("26.0")],
    products: [.library(name: "ExpotionDesign", targets: ["ExpotionDesign"])],
    targets: [.target(name: "ExpotionDesign")]
)
