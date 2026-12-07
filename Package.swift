// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MonitorControl",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CPrivateAPI", path: "Sources/CPrivateAPI"),
        .executableTarget(
            name: "MonitorControl",
            dependencies: ["CPrivateAPI"],
            path: "Sources/MonitorControl",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
    ],
    swiftLanguageVersions: [.v5]
)
