// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "stfu",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "stfu", targets: ["stfu"]),
        .executable(name: "stfu-menubar", targets: ["STFUMenuBar"])
    ],
    targets: [
        .target(
            name: "STFULib",
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "stfu",
            dependencies: ["STFULib"]
        ),
        .executableTarget(
            name: "STFUMenuBar",
            dependencies: ["STFULib"]
        ),
        .testTarget(
            name: "STFULibTests",
            dependencies: ["STFULib"]
        )
    ]
)
