// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Cognize",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/mgriebling/SwiftMath.git", from: "1.4.0")
    ],
    targets: [
        .executableTarget(
            name: "Cognize",
            dependencies: [.product(name: "SwiftMath", package: "SwiftMath")],
            path: "Sources/Cognize"
        )
    ]
)
