// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "vin_hover_engine",
    platforms: [
        .macOS("12.0")
    ],
    products: [
        .library(name: "vin-hover-engine", targets: ["vin_hover_engine"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "vin_hover_engine",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ]
        )
    ]
)
