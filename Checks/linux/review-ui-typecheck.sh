#!/bin/bash
# Checks the review screens that need no album — the card under a neurological test's video and the tests by date
# (Features/CheckReview), the album's grouping and the card of days to analyse (Features/Album), the export for the Mac
# with its model (Features/Exchange) — on Linux, against the stand-ins for SwiftUI and UIKit
# (Checks/linux/ui), with the app's real models, catalogue and measures (the core list of Checks/linux/run.sh).
# The compiler runs as far as SIL (-emit-sil): definite initialisation and missing returns are reported too. It is not
# the iOS SDK; the store-facing wrappers (CheckReviewScreens.swift) and the screens they are shown in are compiled by
# Xcode only.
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
# The core list of run.sh (Foundation only), so the screens are checked against the real models and measures.
CORE="$(sed -n '/^CORE="/,/"$/p' "$ROOT/Checks/linux/run.sh" | sed -e 's/^CORE="//' -e 's/"$//' -e 's/\\$//' | tr '\n' ' ')"
CORE="${CORE//\$APP/$APP}"
VIEWS=("$APP"/Features/CheckReview/CheckMovementPanel.swift "$APP"/Features/CheckReview/NeuroTimelineView.swift "$APP"/Features/Album/ArrangedRecordings.swift
       "$APP"/Features/Album/AnalysisDaysCard.swift "$APP"/Features/Exchange/ExchangeExportModel.swift "$APP"/Features/Exchange/ExchangeExportView.swift)
# shellcheck disable=SC2086
swiftc -emit-sil -wmo -Onone -o /dev/null -parse-as-library -I shim -module-name MoveWellReviewCheck "$UI/review_standins.swift" "$UI/analysis_call_sites.swift" \
  $CORE "$APP/App/UX/UXTokens.swift" "$APP/App/UX/PrimaryActionButton.swift" "$APP/App/UX/AnalysisWords.swift" "${VIEWS[@]}"
echo "review ui: ${#VIEWS[@]} Swift files (the card under a test's video, the tests by date, the arranged album, the days to analyse, the export for the Mac) check against the stand-ins and the real models (no errors)"
