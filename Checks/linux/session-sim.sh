#!/bin/bash
# Runs the recorded exercise's session for real, on Linux: the app's own RecordedExerciseSession, FollowAlongSession and
# engine, ExerciseRecorder and PoseInteraction, in real time (about a minute and a half), against working stand-ins
# (Checks/linux/sim): a Combine whose @Published values deliver, a camera that starts and finishes files after a
# delay, a person made of keypoints, a store that keeps what it is given. It checks the order of things between
# "I'm ready" and the first movement, a continuous session's next file before the rest ends, a late or silent camera,
# a hand that stays up, and what is saved or removed. Not the camera, the movie files or the album: a device test.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP="$ROOT/MoveWell"
SIM="$ROOT/Checks/linux/sim"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
mkdir shim home
for m in Combine UIKit AVFAudio AVFoundation; do
  swiftc -emit-library -emit-module -parse-as-library -module-name $m "$SIM/$m.swift" -I shim -L shim -o shim/lib$m.so
done
export LD_LIBRARY_PATH="$WORK/shim:${LD_LIBRARY_PATH:-}" MOVEWELL_ROOT="$ROOT" HOME="$WORK/home" TMPDIR="$WORK"
swiftc -Onone -DDEBUG -parse-as-library -I shim -L shim -lCombine -lUIKit -lAVFAudio -lAVFoundation \
  "$APP/Features/Exercise/FollowAlong.swift" "$APP/Features/Exercise/FollowAlongPlan.swift" "$APP/Features/Exercise/FollowAlongSession.swift" \
  "$APP/Features/Exercise/ExerciseLibrary.swift" "$APP/Features/Exercise/ExerciseRoutines.swift" "$APP/Features/Exercise/ExercisePlans.swift" \
  "$APP/Features/Exercise/ExerciseStamps.swift" "$APP/Features/Exercise/ExerciseCoach.swift" "$APP/Features/Exercise/ExerciseLandingAction.swift" "$APP/Features/Exercise/ExerciseStagePresentation.swift" "$APP/Features/Exercise/ExerciseStageMapper.swift" \
  "$APP/Features/RecordedExercise/ExerciseRecorder.swift" "$APP/Features/RecordedExercise/RecordedExerciseHelpers.swift" \
  "$APP/Features/RecordedExercise/RecordedExerciseSession.swift" "$APP/Interaction/PoseInteraction.swift" \
  "$APP/Models/ExerciseRecord.swift" "$APP/Models/CaptureLens.swift" "$APP/Models/L10n.swift" "$APP/Motor/MotorRules.swift" \
  "$APP/Services/ExerciseSessionStore.swift" "$APP/Services/Perf.swift" "$APP/App/UX/AnalysisWords.swift" "$APP/Services/AnalysisRequests.swift" \
  "$SIM/session_standins.swift" "$SIM/session_sim_main.swift" -o session-sim
./session-sim > sim.log 2>&1 || { cat sim.log; exit 1; }
grep -c '✓' sim.log >/dev/null
echo "$(tail -1 sim.log)"
