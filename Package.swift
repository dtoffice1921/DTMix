// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MMix",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MMix", targets: ["MMix"])
    ],
    targets: [
        .executableTarget(name: "MMix"),
        .testTarget(
            name: "MMixTests",
            dependencies: ["MMix"]
        )
    ]
)
