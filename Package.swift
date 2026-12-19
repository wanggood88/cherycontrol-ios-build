// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CheryControlProtocol",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [.library(name: "CheryCore", targets: ["CheryCore"])],
    dependencies: [
        .package(path: "sdk/chery-vehicle-sdk/apple")
    ],
    targets: [
        .target(
            name: "CheryCore",
            dependencies: [
                .product(name: "CheryVehicleSDK", package: "apple")
            ],
            path: "CheryControl/Core"
        ),
        .target(name: "CheryWatchProtocol", path: "CheryWatchShared"),
        .target(name: "CheryWidgetStore", path: "CheryWidgetShared", exclude: ["WidgetEntity.swift", "WidgetIntents.swift"]),
        .testTarget(
            name: "CheryCoreTests",
            dependencies: ["CheryCore", "CheryWidgetStore", "CheryWatchProtocol"],
            path: "Tests"
        )
    ]
)
