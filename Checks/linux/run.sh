#!/bin/bash
# Linux (or macOS without Xcode) checks of everything that does not need Apple frameworks:
#  1. unit checks (frame plan, YOLO decoding, luminance, binary tracks, the person's age, legacy JSON,
#     video dates, MP4 export layout and values; analysis when asked: the gate and a day's request; the exchange
#     folder for the Mac: what goes in, the folder as written, then read by the Python reader);
#     Follow Along's timeline, the routines and the done marks;
#     reliability (album writes that fail, the earlier analysis kept during a re-analysis with failures injected and
#     a termination after every file operation, the unattended tier, the formal scoring gate, tapping attempts,
#     public-build scoring); choosing with the body (MoveWell/Interaction) and the recorded exercise's recorder;
#     the UX roadmap's pure parts (one root modal, the Exercise workspace, the exercise screen's projection)
#  2. the two-pass pipeline on a fixture (quick → checkpoint → detail → merge)
#  3. the analysis queue end to end, against small stand-ins for UIKit/AVFoundation/BackgroundTasks
#     (pre-emption, resume, suspension, deletion, migration, retry, background tasks, pause, charging, notifications;
#     analysis when asked: nothing reads a video until the person asks for it or for its day).
# The stand-ins in shim/ only mirror the API surface the app uses; an Xcode build is still required.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP="$ROOT/MoveWell"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
mkdir shim
for m in CoreGraphics Combine BackgroundTasks UserNotifications; do
  swiftc -emit-library -emit-module -parse-as-library -module-name $m "$ROOT/Checks/linux/shim/$m.swift" -I shim -L shim -o shim/lib$m.so
done
for m in UIKit AVFoundation ImageIO; do
  swiftc -emit-library -emit-module -parse-as-library -module-name $m "$ROOT/Checks/linux/shim/$m.swift" -I shim -L shim -lCoreGraphics -o shim/lib$m.so
done
CORE="$APP/Motor/*.swift $APP/Assessment/*.swift $APP/Models/Memory.swift $APP/Models/Person.swift $APP/Models/Checks.swift \
 $APP/Models/VideoDate.swift $APP/Models/L10n.swift $APP/Models/MilestoneSuggestion.swift $APP/Models/PoseArchive.swift $APP/Models/PoseFrame.swift \
 $APP/Models/ExerciseRecord.swift $APP/Models/CaptureLens.swift $APP/Live/SetupAdvisor.swift $APP/Services/ExerciseSessionStore.swift \
 $APP/ExerciseAnalysis/*.swift $APP/Services/ExerciseAnalysisPipeline.swift \
 $APP/Features/Checks/CheckCatalog.swift $APP/Services/AssessmentPipeline.swift \
 $APP/Services/MovementEngine.swift $APP/Services/PoseTemporalRefiner.swift \
 $APP/Services/LocalFiles.swift $APP/Services/Perf.swift $APP/Protocol/ContentDigest.swift $APP/Services/AnalysisSafekeeping.swift $APP/Services/PoseStore.swift $APP/Services/AnalysisPlan.swift $APP/Services/AnalysisRequests.swift $APP/Services/PoseDecoding.swift \
 $APP/Services/AnalysisPipeline.swift $APP/Services/ReviewExport.swift $APP/Services/HandTrack.swift $APP/Services/TouchTrace.swift \
 $APP/InstantHMR/MHR70.swift $APP/InstantHMR/PoseEngine.swift $APP/InstantHMR/HMRTrack.swift $APP/InstantHMR/HMRKinematics.swift \
 $APP/InstantHMR/HMRSeated.swift $APP/Features/Checks/NeuroTimeline.swift $APP/Features/Album/RecordingGroups.swift $APP/Exchange/*.swift"
FLAGS="-O -DDEBUG -parse-as-library -I shim -L shim"
export LD_LIBRARY_PATH="$WORK/shim:${LD_LIBRARY_PATH:-}" MOVEWELL_ROOT="$ROOT" HOME="$WORK/home"
mkdir -p "$HOME"
swiftc $FLAGS -lCoreGraphics $CORE "$ROOT/Checks/linux/date_export_checks.swift" "$ROOT/Checks/linux/setup_checks.swift" "$ROOT/Checks/linux/request_checks.swift" \
  "$ROOT/Checks/linux/exchange_checks.swift" "$ROOT/Checks/linux/unit_main.swift" -o unit
# The exchange checks leave one folder here for the Python reader, which shares nothing with the Swift code.
export MOVEWELL_EXCHANGE_SAMPLE="$WORK/exchange-sample"
./unit > unit.log 2>&1 || { cat unit.log; exit 1; }
echo "unit: $(grep -c '✓' unit.log) date/export, setup, analysis-request and exchange-folder checks · $(tail -1 unit.log)"
python3 "$ROOT/Checks/exchange-reader-check.py" "$MOVEWELL_EXCHANGE_SAMPLE"/MoveYears*
# Follow Along's timeline and state machine, the routines and the done marks (Features/Exercise; Foundation only).
EXERCISE="$APP/Features/Exercise/FollowAlong.swift $APP/Features/Exercise/ExerciseRoutines.swift $APP/Features/Exercise/ExerciseLibrary.swift \
 $APP/Features/Exercise/ExerciseLandingAction.swift $APP/Features/Exercise/ExerciseStamps.swift $APP/Features/Exercise/ExercisePlans.swift \
 $APP/Features/Exercise/ExerciseCoach.swift $APP/Features/Exercise/ExerciseToday.swift"
swiftc $FLAGS -lCombine $EXERCISE $APP/Models/L10n.swift $APP/Motor/MotorRules.swift "$ROOT/Checks/linux/exercise_main.swift" -o exercise
./exercise > exercise.log 2>&1 || { cat exercise.log; exit 1; }
echo "$(tail -1 exercise.log)"
# The UX roadmap's pure parts (Foundation only): the root's one modal at a time and the tips → Photos chain without a
# timer, the Exercise workspace kept across tab switches and language redraws, the exercise screen's projection, and
# opening a part of the app by voice (where each command lands, when it is refused, taken once and while fresh).
UX="$APP/App/UX/PresentationCoordinator.swift $APP/App/UX/RootTabs.swift $APP/App/UX/VoiceCommand.swift $APP/Features/Exercise/ExerciseWorkspaceState.swift $APP/Features/Exercise/FollowAlongPlan.swift \
 $APP/Features/Exercise/ExerciseStagePresentation.swift $APP/Features/Exercise/ExerciseStageMapper.swift $APP/Interaction/PoseInteraction.swift \
 $APP/Models/ExerciseRecord.swift $APP/Models/CaptureLens.swift"
swiftc $FLAGS -lCombine $EXERCISE $UX $APP/Models/L10n.swift $APP/Motor/MotorRules.swift $APP/Services/Perf.swift \
  "$ROOT/Checks/linux/ux_main.swift" "$ROOT/Checks/linux/ux_stage_checks.swift" "$ROOT/Checks/linux/voice_checks.swift" -o ux
./ux > ux.log 2>&1 || { cat ux.log; exit 1; }
echo "$(tail -1 ux.log)"
swiftc $FLAGS -lCoreGraphics $CORE "$ROOT/Checks/linux/pipeline_main.swift" -o pipeline && ./pipeline | tail -1
# Choosing with the body (MoveWell/Interaction; Foundation only): two zones, dwell on acquisition time, release,
# windows, one person, the gate — the Pose Control plan's INT-02 … INT-08 on synthetic people, and random runs.
swiftc $FLAGS "$APP/Interaction/PoseInteraction.swift" "$ROOT/Checks/linux/interaction_main.swift" -o interaction
./interaction > interaction.log 2>&1 || { cat interaction.log; exit 1; }
echo "$(tail -1 interaction.log)"
# The recorded exercise's recorder and records (CAP-02/03/05/06 at the recorder's level).
swiftc $FLAGS -lCoreGraphics $CORE "$APP/Features/RecordedExercise/ExerciseRecorder.swift" "$APP/Features/RecordedExercise/RecordedExerciseHelpers.swift" \
  "$APP/Interaction/PoseInteraction.swift" "$ROOT/Checks/linux/recorder_main.swift" -o recorder
./recorder > recorder.log 2>&1 || { cat recorder.log; exit 1; }
echo "$(tail -1 recorder.log)"
# The exercise measures (MoveWell/ExerciseAnalysis; Foundation only): the table against the library, the labels of a
# video's time, and the angles of synthetic people with known poses seen by tilted, turned, noisy cameras.
swiftc $FLAGS "$APP"/ExerciseAnalysis/*.swift "$APP/Models/ExerciseRecord.swift" "$APP/Models/CaptureLens.swift" \
  "$ROOT/Checks/linux/exercise_measures_main.swift" -o measures
./measures > measures.log 2>&1 || { cat measures.log; exit 1; }
echo "$(tail -1 measures.log)"
# The review of a neurological test's video and of a video that shows only the upper body (Foundation only): the labels
# of a test video's time, the curves and the elbow's range on a synthetic arm, the list by date, what the camera saw of
# the body, the digest that reports nothing about legs it did not see, and the 3D figure drawn seated.
swiftc $FLAGS -lCoreGraphics $CORE "$ROOT/Checks/linux/check_review_main.swift" -o checkreview
./checkreview > checkreview.log 2>&1 || { cat checkreview.log; exit 1; }
echo "$(tail -1 checkreview.log)"
# ProtocolKit's sources (ContentDigest is in CORE already): the tapping session's shadow (ScreenTapPilot) reaches them.
PROTOCOL="$(ls "$APP"/Protocol/*.swift | grep -v /ContentDigest.swift)"
# Release reliability with failures injected: album writes, the kept earlier analysis at every crash point, and the
# public build's scoring (built without MOVEWELL_RESEARCH).
swiftc $FLAGS -lCoreGraphics $CORE "$APP/App/DisplayPolicy.swift" "$APP/Features/Checks/CheckSummary.swift" "$APP/Features/Checks/CheckResultStatus.swift" \
  "$APP/Features/Checks/TestSessions.swift" "$APP/Features/Checks/TapAttempt.swift" "$APP/Features/Unattended/UnattendedEligibility.swift" \
  $PROTOCOL "$APP/Features/Checks/ScreenTapPilot.swift" "$ROOT"/Checks/linux/reliability_*.swift -o reliability
./reliability > reliability.log 2>&1 || { cat reliability.log; exit 1; }
echo "$(tail -1 reliability.log)"
# ProtocolKit (MoveWell/Protocol) without XCTest: the compiled protocols and the Gate C pilot — the touchscreen screen's
# tapping logic and the screenTap protocol in shadow on the same events (Tests/ProtocolKitTests has the rest).
swiftc $FLAGS -lCoreGraphics $CORE $PROTOCOL "$APP/Features/Checks/TapAttempt.swift" "$APP/Features/Checks/ScreenTapPilot.swift" \
  "$ROOT/Checks/linux/protocol_main.swift" -o protocol
./protocol > protocol.log 2>&1 || { cat protocol.log; exit 1; }
echo "$(tail -1 protocol.log)"
# The iOS 26 continued-task code is gated on the Swift 6.2 compiler; type-check it here too.
sed 's/#if compiler(>=6.2)/#if true/' "$APP/Services/BackgroundWork.swift" > BackgroundWork+check.swift
# The queue checks follow the motor engine's results, so the store is built as a research build
# (MOVEWELL_RESEARCH: LocalStore runs the rule book; the public app does not).
swiftc $FLAGS -DMOVEWELL_RESEARCH -lCoreGraphics -lCombine -lUIKit -lAVFoundation -lImageIO -lBackgroundTasks -lUserNotifications \
  $CORE "$APP/App/DisplayPolicy.swift" \
  "$APP/Services/LocalStore.swift" "$APP/Services/LocalStore+Analysis.swift" "$APP/Services/LocalStore+Checks.swift" \
  "$APP/Services/LocalStore+Background.swift" "$APP/Services/AnalysisNotifier.swift" BackgroundWork+check.swift \
  "$ROOT/Checks/linux/fakes.swift" "$ROOT/Checks/linux/store_main.swift" -o store
cp "$APP/Motor/Resources/rules.json" "$APP/Motor/Resources/sources.json" .
./store > store.log 2>&1 || { cat store.log; exit 1; }
echo "store: $(grep -c '✓' store.log) checks · $(tail -1 store.log)"
