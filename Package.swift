// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Pulgar",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Actualizaciones dentro de la app.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1"),
    ],
    targets: [
        // Lógica de gestos: sin AppKit ni hardware, para poder probarla.
        .target(name: "GestureCore"),
        // Declaraciones de las API privadas de Apple que hacen falta.
        .target(name: "CMultitouch"),
        .executableTarget(
            name: "Pulgar",
            dependencies: ["GestureCore", "CMultitouch", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [
                .unsafeFlags(["-F/System/Library/PrivateFrameworks",
                              "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
                .linkedFramework("MultitouchSupport"),
            ]),
        .testTarget(name: "GestureCoreTests", dependencies: ["GestureCore"]),
        .testTarget(name: "AppTests", dependencies: ["Pulgar", "GestureCore"]),
    ],
    swiftLanguageModes: [.v5]
)
