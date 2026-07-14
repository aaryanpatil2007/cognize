// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Glance",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/mgriebling/SwiftMath.git", from: "1.4.0")
    ],
    targets: [
        .executableTarget(
            name: "Glance",
            dependencies: [.product(name: "SwiftMath", package: "SwiftMath")],
            path: "Sources/Glance"
        )
    ]
)
