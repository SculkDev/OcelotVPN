// swift-tools-version:6.0
import Foundation
import PackageDescription

// openconnect is built from the surrounding source tree by `make openconnect`,
// which installs it here. Absolute paths keep the linker flags independent of
// whatever directory SwiftPM happens to invoke the compiler from.
let packageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let openconnectRoot = packageDirectory + "/.build/oc-root"

let package = Package(
    name: "Ocelot",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "OcelotKit",
            dependencies: ["COpenConnect"],
            path: "Sources/OcelotKit",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "Ocelot",
            dependencies: ["OcelotKit"],
            path: "Sources/Ocelot",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // C shim over libopenconnect: Swift cannot implement the library's
        // variadic progress callback, and this is where that is bridged.
        .target(
            name: "COpenConnect",
            path: "Sources/COpenConnect",
            linkerSettings: [
                .unsafeFlags([
                    "-L\(openconnectRoot)/lib",
                    "-lopenconnect",
                    // In the shipped bundle the dylib sits in Contents/Frameworks;
                    // the build-tree path keeps `swift test` and `swift run` working.
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                    "-Xlinker", "-rpath", "-Xlinker", "\(openconnectRoot)/lib",
                ])
            ]
        ),
        .target(
            name: "OcelotSession",
            dependencies: ["OcelotKit", "COpenConnect"],
            path: "Sources/OcelotSession",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "OcelotHelper",
            dependencies: ["OcelotKit", "OcelotSession"],
            path: "Sources/OcelotHelper",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "OcelotSessionTests",
            dependencies: ["OcelotSession", "OcelotKit"],
            path: "Tests/OcelotSessionTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
