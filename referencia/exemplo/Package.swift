// swift-tools-version: 6.0
// Copyright (c) 2026 Oscar Neris (https://github.com/osnrjr)
// SPDX-License-Identifier: MIT

import Foundation
import PackageDescription

// A pasta guarda o mesmo exemplo em várias linguagens. Cada alvo usa só o seu arquivo e ignora todos os outros.
// O Swift guarda esta lista em cache: depois de criar um arquivo na pasta, use --manifest-cache none.
let pasta = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let arquivos = try FileManager.default.contentsOfDirectory(atPath: pasta).filter { !$0.hasPrefix(".") }.sorted()
func outros(_ meu: String) -> [String] { arquivos.filter { $0 != meu } }

let package = Package(
    name: "loja",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(name: "lnln", path: "../swift"),
        // SQLite empacotado pelo projeto Swift. Só o exemplo usa.
        .package(url: "https://github.com/swiftlang/swift-toolchain-sqlite.git", from: "1.0.0"),
    ],
    targets: [
        .target(
            name: "Loja",
            dependencies: [
                .product(name: "LNLN", package: "lnln"),
                .product(name: "SwiftToolchainCSQLite", package: "swift-toolchain-sqlite"),
            ],
            path: ".", exclude: outros("loja.swift"), sources: ["loja.swift"]),
        .testTarget(
            name: "TestarLoja", dependencies: ["Loja"], path: ".", exclude: outros("testar_loja.swift"), sources: ["testar_loja.swift"]),
    ]
)
