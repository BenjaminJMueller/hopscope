// swift-tools-version:5.10
//
// Native macOS-App (AppKit). Bauen: scripts/bauen.sh (nur auf macOS).
// Der sichtbare Name der App steht nur in packaging/app.env.

import PackageDescription

let package = Package(
    name: "App",
    defaultLocalization: "de",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "App", targets: ["App"]),
    ],
    dependencies: [
        // Updates (MIT, siehe THIRD_PARTY_NOTICES.md)
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        // Reine Logik ohne Oberfläche und ohne Bluetooth-Zugriff, testbar
        .target(name: "BluetoothKit", path: "Sources/BluetoothKit"),
        .executableTarget(
            name: "App",
            dependencies: ["BluetoothKit", .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/App",
            linkerSettings: [
                .linkedFramework("IOBluetooth"),
                .linkedFramework("IOBluetoothUI"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("CoreWLAN"),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .testTarget(
            name: "BluetoothKitTests",
            dependencies: ["BluetoothKit"],
            path: "Tests/BluetoothKitTests"
        ),
    ]
)
