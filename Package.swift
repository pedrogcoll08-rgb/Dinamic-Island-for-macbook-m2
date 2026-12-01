// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IslaDinamica",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(name: "IslaDinamica", path: "Sources/IslaDinamica")
    ],
    swiftLanguageModes: [.v5]
)
