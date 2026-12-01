#!/bin/bash
# The package's XCTest targets on Linux (Package.swift: ProtocolKitTests, AssessmentKitTests, MotorKitTests).
# Run it through the check copy, which splits the two expressions Swift 6.0.3 cannot type-check in time:
#   bash Checks/linux/in-check-copy.sh Checks/linux/swift-test.sh
set -euo pipefail
swift test 2>&1 | tail -n 30
