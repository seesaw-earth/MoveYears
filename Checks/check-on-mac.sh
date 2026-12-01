#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
check_dir="$(mktemp -d)"
trap 'rm -rf "$check_dir"' EXIT
# Rule engine: bit-for-bit parity with the Python reference (Research/motor-rules) on 16 fixtures; the assessment
# module's parity; ProtocolKit (compiled protocols, validator, reducer, journal, recovery, publication).
swift test -c release
# Protocols: the compiled outputs match their sources, and each compiler gate fails on a copy of the library
# (needs pyyaml and jsonschema>=4.18).
python3 ProtocolLibrary/compile.py --check
python3 ProtocolLibrary/tests/test_compile.py
xcrun swiftc -parse-as-library \
  MoveWell/Motor/*.swift \
  MoveWell/Assessment/*.swift \
  MoveWell/Models/MilestoneSuggestion.swift \
  MoveWell/Models/Memory.swift \
  MoveWell/Models/ExerciseRecord.swift \
  MoveWell/ExerciseAnalysis/*.swift \
  MoveWell/Models/CaptureLens.swift \
  MoveWell/Models/Person.swift \
  MoveWell/Models/Checks.swift \
  MoveWell/Models/L10n.swift \
  MoveWell/Services/MovementEngine.swift \
  MoveWell/Services/PoseTemporalRefiner.swift \
  Checks/MovementEngineChecks.swift -o "$check_dir/movement-checks"
"$check_dir/movement-checks"
xcodebuild -project MoveWell.xcodeproj \
  -scheme MoveWell -configuration Debug \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$check_dir/DerivedData" CODE_SIGNING_ALLOWED=NO build
