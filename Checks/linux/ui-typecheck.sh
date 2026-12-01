#!/bin/bash
# Type-checks the onboarding screens (Features/Onboarding) and the 3D figure renderer, on Linux
# or on a Mac without Xcode, against stand-ins for SwiftUI and simd (Checks/linux/ui). It catches wrong
# argument labels, types, generics and builder mistakes; it is not the iOS SDK, so an Xcode build is
# still required.
#  - ui/SwiftUI.swift, ui/simd.swift: the API surface these files use, with the iOS 17 signatures.
#    Calibrated on BodyFigure.swift, which is known to build in Xcode.
#  - ui/app_standins.swift: the app code that is too heavy to check here (L10n, Theme, the 3D track …).
#  - ui/call_sites.swift: the lines added to RootView.swift and RecordView.swift, as written there.
#    Keep it in step with those two files.
# Needs Swift 5.9 or later.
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
swiftc -emit-module -parse-as-library -module-name CoreGraphics "$ROOT/Checks/linux/shim/CoreGraphics.swift" -emit-module-path shim/CoreGraphics.swiftmodule
swiftc -emit-module -parse-as-library -module-name simd "$UI/simd.swift" -emit-module-path shim/simd.swiftmodule
swiftc -emit-module -parse-as-library -I shim -module-name Combine "$ROOT/Checks/linux/shim/Combine.swift" -emit-module-path shim/Combine.swiftmodule
swiftc -emit-module -parse-as-library -I shim -module-name SwiftUI "$UI/SwiftUI.swift" "$UI/SwiftUI+exercise.swift" "$UI/SwiftUI+touch.swift" "$UI/SwiftUI+ux.swift" -emit-module-path shim/SwiftUI.swiftmodule
swiftc -emit-sil -wmo -Onone -o /dev/null -parse-as-library -I shim -module-name MoveWellUICheck \
  "$UI/app_standins.swift" "$UI/call_sites.swift" \
  "$APP/InstantHMR/MHR70.swift" "$APP/InstantHMR/PoseEngine.swift" "$APP/Models/PoseFrame.swift" \
  "$APP/Services/EnvironmentValidator.swift" "$APP/Features/Pose/BodyFigure.swift" \
  "$APP"/App/UX/*.swift "$APP/Services/AnalysisRequests.swift" "$APP/App/Brand.swift" "$APP/Services/Perf.swift" "$APP/Features/Onboarding/OnboardingView.swift" \
  "$APP/Features/Dashboard/RecordsTab.swift"
# MoveWell: the onboarding pages now use SF Symbols, Circle and Label(title:icon:); the SwiftUI stand-in may need
# those added before this passes.
echo "ui: the onboarding screens, BodyFigure and the Records tab type-check against the SwiftUI stand-in (no errors)"
