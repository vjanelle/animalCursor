// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AnimalCursor",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "AnimalKit"),
        .executableTarget(name: "AnimalCursor", dependencies: ["AnimalKit"]),
        .executableTarget(name: "ArtPreview", dependencies: ["AnimalKit"], path: "Tools/Preview"),
        .testTarget(name: "AnimalKitTests", dependencies: ["AnimalKit"])
    ]
)
