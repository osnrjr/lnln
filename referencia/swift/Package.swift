// swift-tools-version: 6.0
// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

import PackageDescription

let package = Package(
    name: "lnln",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        .library(name: "LNLN", targets: ["LNLN"]),
        .executable(name: "registro", targets: ["registro"]),
    ],
    dependencies: [
        // HMAC-SHA256. Nos sistemas da Apple, repassa ao CryptoKit; no Linux, traz a própria implementação.
        .package(url: "https://github.com/apple/swift-crypto.git", "4.0.0"..<"6.0.0")
    ],
    targets: [
        .target(name: "LNLN", dependencies: [.product(name: "Crypto", package: "swift-crypto")]),
        .executableTarget(name: "registro", dependencies: ["LNLN"]),
        .executableTarget(name: "comparar", dependencies: ["LNLN"]),
        .testTarget(name: "LNLNTests", dependencies: ["LNLN", "registro"]),
    ]
)
