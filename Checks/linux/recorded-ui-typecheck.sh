#!/bin/bash
# Type-checks the TV screens and the recorded exercise (Live/TVDisplay.swift, Features/RecordedExercise, the
# interaction core, the exercise records) together with the Exercise tab, on Linux, against stand-ins for SwiftUI,
# UIKit (with its scene types), WebKit, AVFoundation and the audio session (Checks/linux/ui) and for the app code
# they reach (ui/recorded_standins.swift: the camera, the live pose, the setup check, the store, the unattended
# stage). It catches wrong labels, types, generics, builder and isolation mistakes; it is not the iOS SDK (the iOS 27
# scene-accessory code is behind `#if compiler(>=6.4)` and is not checked here), so an Xcode build is still needed.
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
mod UIKit "$UI/UIKit.swift" "$UI/UIKit+scenes.swift" "$UI/UIKit+layers.swift"
mod WebKit "$UI/WebKit.swift"
mod AVFAudio "$UI/AVFAudio.swift"
mod AVFoundation "$UI/AVFoundation.swift"
FILES=("$APP/Live/TVDisplay.swift" "$APP/Live/LiveCameraView.swift" "$APP/Interaction/PoseInteraction.swift" "$APP/Models/ExerciseRecord.swift" "$APP/Models/CaptureLens.swift"
       "$APP/Services/ExerciseSessionStore.swift" "$APP/Services/Perf.swift" "$APP/App/Brand.swift")
# The recorded exercises' review: the movement card and the trends (their store-facing screen, ExerciseTrendsScreen, needs
# the album and is left to Xcode), with the measures themselves (MoveWell/ExerciseAnalysis; run in Checks/linux/run.sh).
REVIEW=("$APP/Features/ExerciseReview/ExerciseMeasureWords.swift" "$APP/Features/ExerciseReview/ExerciseMovementPanel.swift"
        "$APP/Features/ExerciseReview/ExerciseTrendsView.swift")
swiftc -emit-sil -wmo -Onone -o /dev/null -parse-as-library -I shim -module-name MoveWellRecordedCheck "$UI/recorded_standins.swift" "${FILES[@]}" \
  "$APP"/App/UX/*.swift "$APP/Services/AnalysisRequests.swift" "$APP"/Features/Exercise/*.swift "$APP"/Features/RecordedExercise/*.swift "$APP"/Features/ExerciseMirror/*.swift \
  "$APP"/ExerciseAnalysis/*.swift "${REVIEW[@]}"
echo "recorded ui: $(( ${#FILES[@]} + ${#REVIEW[@]} + $(ls "$APP"/Features/Exercise/*.swift "$APP"/Features/RecordedExercise/*.swift "$APP"/Features/ExerciseMirror/*.swift "$APP"/ExerciseAnalysis/*.swift | wc -l) )) Swift files (the TV screens, the recorded exercise and its review, the Exercise tab) type-check against the stand-ins (no errors)"
