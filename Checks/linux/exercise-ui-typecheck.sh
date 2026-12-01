#!/bin/bash
# Type-checks the Exercise tab (Features/Exercise: the library, the viewer, My routines, Follow Along and their
# screens) on Linux or on a Mac without Xcode, against stand-ins for SwiftUI, UIKit, WebKit and the audio session
# (Checks/linux/ui: SwiftUI.swift + SwiftUI+exercise.swift, UIKit.swift, WebKit.swift, AVFAudio.swift) and for the
# app code it reaches (ui/exercise_standins.swift). It catches wrong argument labels, types, generics, builder and
# isolation mistakes; it is not the iOS SDK, so an Xcode build is still required. Needs Swift 5.9 or later.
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
mod simd "$UI/simd.swift"
mod SwiftUI "$UI/SwiftUI.swift" "$UI/SwiftUI+exercise.swift" "$UI/SwiftUI+touch.swift" "$UI/SwiftUI+recorded.swift" "$UI/SwiftUI+ux.swift" "$UI/SwiftUI+records.swift" "$UI/SwiftUI+review.swift"
mod UIKit "$UI/UIKit.swift"
mod WebKit "$UI/WebKit.swift"
mod AVFAudio "$UI/AVFAudio.swift"
swiftc -emit-sil -wmo -Onone -o /dev/null -parse-as-library -I shim -module-name MoveWellExerciseCheck "$UI/exercise_standins.swift" "$UI/exercise_tv_standins.swift" "$APP/Services/Perf.swift" "$APP/Interaction/PoseInteraction.swift" "$APP/Models/ExerciseRecord.swift" "$APP/Models/CaptureLens.swift" \
  "$APP"/App/UX/*.swift "$APP/Services/AnalysisRequests.swift" "$APP"/Features/Exercise/*.swift
echo "exercise ui: $(ls "$APP"/Features/Exercise/*.swift | wc -l | tr -d ' ') Swift files of the Exercise tab type-check against the stand-ins (no errors)"
