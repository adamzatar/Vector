// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Vector2FA",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "App", targets: ["App"]),
        .executable(name: "Run", targets: ["Run"]),
    ],
    dependencies: [
        // Vapor + Fluent
        .package(url: "https://github.com/vapor/vapor.git", from: "4.115.0"),
        .package(url: "https://github.com/vapor/fluent.git", from: "4.12.0"),
        .package(url: "https://github.com/vapor/fluent-sqlite-driver.git", from: "4.8.0"),
        .package(url: "https://github.com/vapor/fluent-postgres-driver.git", from: "2.10.0"),
        // For `import FluentSQL`
        .package(url: "https://github.com/vapor/fluent-kit.git", from: "1.0.0"),
        // APNs
        .package(url: "https://github.com/vapor/apns.git", from: "4.2.0"),
        // Crypto
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.14.0"),
        // AWS (Soto v6)
        .package(url: "https://github.com/soto-project/soto.git", from: "6.8.0"),
        .package(url: "https://github.com/soto-project/soto-core.git", from: "6.5.0"),
    ],
    targets: [
        .target(
            name: "App",
            dependencies: [
                .product(name: "Vapor", package: "vapor"),
                .product(name: "Fluent", package: "fluent"),
                .product(name: "FluentSQLiteDriver", package: "fluent-sqlite-driver"),
                .product(name: "FluentPostgresDriver", package: "fluent-postgres-driver"),
                .product(name: "FluentSQL", package: "fluent-kit"),
                .product(name: "VaporAPNS", package: "apns"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "SotoSESv2", package: "soto"),
                .product(name: "SotoCore", package: "soto-core"),
            ],
            path: "Sources/App",
            exclude: [
                "Routes/TOTPRoutes.swift.bak",
                "Routes/TOTPRoutes.swift.bak.dupfix",
                "Resources/Config/apns-auth-key.p8",
                "Resources/.DS_Store",
                "Resources/Email/Templates/.DS_Store"
            ],
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "Run",
            dependencies: ["App"],
            path: "Sources/Run",
            exclude: ["_Commands.swift.disabled"]
        ),
        .testTarget(
            name: "AppTests",
            dependencies: [
                "App",
                .product(name: "XCTVapor", package: "vapor")
            ],
            path: "Tests/AppTests"
        ),
    ]
)
