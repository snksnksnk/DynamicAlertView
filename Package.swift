// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DynamicAlertView",
    platforms: [.iOS(.v17)],
    products: [.library(name: "DynamicAlertView", targets: ["DynamicAlertView"])],
    targets: [
        .target(name: "DynamicAlertView"),
        .testTarget(name: "DynamicAlertViewTests", dependencies: ["DynamicAlertView"])
    ]
)
