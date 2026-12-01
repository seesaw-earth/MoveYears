#!/bin/bash
# Type-checks the touchscreen tests' screen (Features/Checks/TouchTestView.swift, with TapAttempt.swift) on Linux or on
# a Mac without Xcode, against the SwiftUI / UIKit stand-ins (Checks/linux/ui: SwiftUI.swift + SwiftUI+exercise.swift
# + SwiftUI+touch.swift, UIKit.swift) and stand-ins for the app code it reaches
# (ui/exercise_standins.swift, ui/touch_standins.swift). It catches wrong labels, types, builder and optional-chaining
# mistakes; it is not the iOS SDK, so an Xcode build is still required. Needs Swift 5.9 or later. On Swift 6.0.3 on
# Linux, NeuroMeasures.swift's `let w = (-m...m).map …` needs the same split copy as run.sh.
# The compiler runs as far as SIL (-emit-sil), not only the type checker: its flow diagnostics — a property used before
# every stored property is initialised, a missing return, a `let` assigned twice — are reported as well (a plain
# -typecheck passes those; one such mistake in RecordedExerciseSession's initialiser was found this way, 2026-11-27).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP="$ROOT/MoveWell"
UI="$ROOT/Checks/linux/ui"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
mkdir shim
mod() { local name="$1"; shift; swiftc -emit-module -parse-as-library -I shim -module-name "$name" "$@" -emit-module-path "shim/$name.swiftmodule"; }
mod CoreGraphics "$ROOT/Checks/linux/shim/CoreGraphics.swift"
mod Combine "$ROOT/Checks/linux/shim/Combine.swift"
mod SwiftUI "$UI/SwiftUI.swift" "$UI/SwiftUI+exercise.swift" "$UI/SwiftUI+touch.swift" "$UI/SwiftUI+ux.swift"
mod UIKit "$UI/UIKit.swift"
mod AVFAudio "$UI/AVFAudio.swift"
swiftc -emit-sil -wmo -Onone -o /dev/null -parse-as-library -I shim -module-name MoveWellTouchCheck "$UI/exercise_standins.swift" "$UI/touch_standins.swift" \
  "$APP/Models/Checks.swift" "$APP/Models/Person.swift" "$APP"/Assessment/*.swift "$APP/Services/TouchTrace.swift" \
  "$APP/Features/Checks/TapAttempt.swift" "$APP/Features/Checks/ScreenTapPilot.swift" "$APP"/Protocol/*.swift "$APP"/App/UX/*.swift "$APP/Services/AnalysisRequests.swift" "$APP/Services/Perf.swift" "$APP/Features/Checks/TouchTestView.swift"
echo "touch ui: TouchTestView and TapAttempt type-check against the stand-ins (no errors)"
