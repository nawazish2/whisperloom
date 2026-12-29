// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Whisperloom",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(name: "WhisperloomCore", targets: ["WhisperloomCore"]),
        .executable(name: "Whisperloom", targets: ["Whisperloom"]),
        .executable(name: "whisperloom-bench", targets: ["WhisperloomBench"])
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.0"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "WhisperloomCore",
            dependencies: [
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "Sources/WhisperloomCore",
            swiftSettings: [
                .enableUpcomingFeature("NonisolatedNonsendingByDefault")
            ],
            linkerSettings: [
                .linkedFramework("Accelerate"),
                .linkedFramework("AppKit"),
                .linkedFramework("AVFAudio"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Contacts"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Speech"),
                .linkedFramework("FoundationModels"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon")
            ]
        ),
        .executableTarget(
            name: "Whisperloom",
            dependencies: ["WhisperloomCore"],
            path: "Sources/Whisperloom",
            swiftSettings: [
                .enableUpcomingFeature("NonisolatedNonsendingByDefault")
            ]
        ),
        .executableTarget(
            name: "WhisperloomBench",
            dependencies: ["WhisperloomCore"],
            path: "Sources/WhisperloomBench",
            swiftSettings: [
                .enableUpcomingFeature("NonisolatedNonsendingByDefault")
            ]
        ),
        .testTarget(
            name: "WhisperloomTests",
            dependencies: ["WhisperloomCore"],
            path: "Tests/WhisperloomTests"
        )
    ]
)
