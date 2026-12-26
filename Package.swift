// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Kenar",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Kenar", targets: ["Kenar"])],
    targets: [
        .target(name: "EdgeCore"),
        .target(name: "KenarDevice", linkerSettings: [.linkedFramework("CoreFoundation")]),
        .executableTarget(name: "Kenar", dependencies: ["EdgeCore", "KenarDevice"]),
        .executableTarget(name: "KenarChecks", dependencies: ["EdgeCore"], path: "Tests/Checks")
    ]
)
