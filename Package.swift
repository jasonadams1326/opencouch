// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "opencouch",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(name: "COpus", pkgConfig: "opus", providers: [.brew(["opus"])]),
        .target(name: "CouchCore"),
        .executableTarget(name: "opencouch", dependencies: ["CouchCore", "COpus"]),
        .testTarget(name: "CouchCoreTests", dependencies: ["CouchCore"]),
    ]
)
