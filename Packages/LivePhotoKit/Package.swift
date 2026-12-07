// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "LivePhotoKit",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "LivePhotoKit", targets: ["LivePhotoKit"]),
        .executable(name: "livephoto", targets: ["livephoto"]),
    ],
    targets: [
        .target(name: "LivePhotoKit", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "livephoto", dependencies: ["LivePhotoKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "LivePhotoKitTests", dependencies: ["LivePhotoKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
