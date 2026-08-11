// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NeuralKE",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "NeuralKE",
            path: "Sources/NeuralKE"
        )
    ]
)
