// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "KindleCompanion",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "KindleCompanion", targets: ["KindleCompanion"])
    ],
    targets: [
        .executableTarget(
            name: "KindleCompanion",
            path: "Sources/KindleCompanion"
        )
    ]
)
