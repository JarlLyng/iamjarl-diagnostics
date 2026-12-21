// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "IAMJARLDiagnostics",
    // sentry-cocoa 9's own floors. The apps' floors are higher.
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [
        .library(name: "IAMJARLDiagnostics", targets: ["IAMJARLDiagnostics"])
    ],
    dependencies: [
        // One exact version. What reaches Sentry depends on SDK internals (the INSTALLATION
        // file, the default user), so an upgrade is a deliberate change with an envelope test,
        // never a resolver's choice. See README, "Upgrading sentry-cocoa".
        .package(url: "https://github.com/getsentry/sentry-cocoa", exact: "9.34.0")
    ],
    targets: [
        .target(
            name: "IAMJARLDiagnostics",
            dependencies: [.product(name: "Sentry", package: "sentry-cocoa")],
            path: "Sources/IAMJARLDiagnostics"
        ),
        .testTarget(
            name: "IAMJARLDiagnosticsTests",
            dependencies: ["IAMJARLDiagnostics", .product(name: "Sentry", package: "sentry-cocoa")],
            path: "Tests/IAMJARLDiagnosticsTests"
        ),
    ]
)
