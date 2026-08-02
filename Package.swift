// swift-tools-version:5.9
import Foundation
import PackageDescription

// Link paths relative to the package root, not the working directory.
let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path

let package = Package(
    name: "ntty",
    platforms: [.macOS(.v13)],
    targets: [
        .systemLibrary(name: "CGhostty", path: "Sources/CGhostty"),
        .executableTarget(
            name: "ntty",
            dependencies: ["CGhostty"],
            path: "Sources/ntty",
            linkerSettings: [
                .unsafeFlags([
                    "-L", packageRoot + "/vendor/ghostty/zig-out/lib",
                ]),
                .linkedLibrary("ghostty"),
                .linkedLibrary("c++"),
                .linkedLibrary("z"),
                .linkedFramework("AppKit"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("CoreText"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("IOSurface"),
                .linkedFramework("Carbon"),
                .linkedFramework("UniformTypeIdentifiers"),
            ]
        ),
    ]
)
