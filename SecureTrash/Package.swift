// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SecureTrash",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "SecureTrashCore",
            targets: ["SecureTrashCore"]
        ),
        .executable(
            name: "SecureTrash",
            targets: ["SecureTrashApp"]
        )
    ],
    targets: [
        .target(
            name: "SecureTrashCore",
            path: "Sources/SecureTrashCore"
        ),
        .executableTarget(
            name: "SecureTrashApp",
            dependencies: ["SecureTrashCore"],
            path: "Sources/SecureTrashApp"
        ),
        .testTarget(
            name: "SecureTrashCoreTests",
            dependencies: ["SecureTrashCore"],
            path: "Tests/SecureTrashCoreTests"
        )
    ]
)
