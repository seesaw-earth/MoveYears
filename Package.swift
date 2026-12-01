// swift-tools-version:5.9
// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Builds the Foundation-only modules as libraries so they can be unit tested with `swift test` on macOS or
// Linux: the motor rule engine (MoveWell/Motor), the older-adult assessment module (MoveWell/Assessment:
// standards, scoring, video estimates) and the protocol runtime (MoveWell/Protocol: compiled definitions, the pure
// reducer, the journal, publication; PROTOCOL_RUNTIME.md). The iOS app compiles the same files directly. ProtocolKit
// knows measurement IDs and result contracts, not AssessmentKit or MotorKit: no dependency between them.
import PackageDescription

let package = Package(
    name: "MoveWellKits",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [.library(name: "MotorKit", targets: ["MotorKit"]),
               .library(name: "AssessmentKit", targets: ["AssessmentKit"]),
               .library(name: "ProtocolKit", targets: ["ProtocolKit"])],
    targets: [
        .target(name: "MotorKit", path: "MoveWell/Motor", exclude: ["Resources"]),
        .testTarget(name: "MotorKitTests", dependencies: ["MotorKit"], path: "Tests/MotorKitTests",
                    exclude: ["Fixtures"]),
        .target(name: "AssessmentKit", path: "MoveWell/Assessment", exclude: ["Resources"]),
        .testTarget(name: "AssessmentKitTests", dependencies: ["AssessmentKit"], path: "Tests/AssessmentKitTests",
                    exclude: ["Fixtures"]),
        // The compiled protocols (Resources) are read by the tests from the repository, not bundled into the package.
        .target(name: "ProtocolKit", path: "MoveWell/Protocol", exclude: ["Resources"]),
        .testTarget(name: "ProtocolKitTests", dependencies: ["ProtocolKit"], path: "Tests/ProtocolKitTests"),
    ]
)
