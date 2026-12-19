// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BarBay",
    defaultLocalization: "zh",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "BarBay",
            path: "MacStatusLand",
            exclude: ["Info.plist", "Entitlements.entitlements"],
            resources: [
                .process("Resources")
            ]
        )
    ]
)
