<p align="center">
  <img src=".github/readme/icon.png" width="112" alt="MoveYears app icon">
</p>

<h1 align="center">MoveYears: Movement &amp; Mobility</h1>

<p align="center">
  <b>Understand how you move. Keep doing what you love.</b><br>
  了解自己的运动能力，继续做自己喜欢的事情。
</p>

<p align="center">
  <a href="https://apps.apple.com/us/app/moveyears-movement-mobility/id6840822598"><img src="https://img.shields.io/badge/App%20Store-Download-0D96F6?logo=apple&logoColor=white" alt="Download on the App Store"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-AGPL--3.0-blue" alt="License: AGPL-3.0"></a>
  <img src="https://img.shields.io/badge/iOS-17%2B-black?logo=apple&logoColor=white" alt="iOS 17 or later">
</p>

<p align="center">
  <a href="https://seesaw-earth.github.io/MoveYears/">Website</a> ·
  <a href="https://seesaw-earth.github.io/MoveYears/privacy.html">Privacy</a> ·
  <a href="https://seesaw-earth.github.io/MoveYears/support.html">Support</a> ·
  <a href="https://apps.apple.com/us/app/moveyears-movement-mobility/id6840822598">App Store</a>
</p>

<p align="center">
  <a href="https://seesaw-earth.github.io/MoveYears/"><img src="docs/moveyears-promo-poster.jpg" width="820" alt="The setup: the TV shows a 3D figure, the iPhone stands in front of it and films you from about 2 metres, and you choose by raising a hand"></a>
</p>

MoveYears is a free iPhone app for exercise and movement tests at home. Follow a 3D figure, film yourself if you
want to, and see how you moved in 3D. Everything runs on the phone: no account, no cloud service, no ads or tracking.

## What it does

- **Exercise.** 50 neck, upper-body and trunk movements, seated or standing, shown by a 3D figure you follow along
  with. Weekly plans, your own routines, and a stamp on each day you moved.
- **Checks.** The movement tests clinicians use with older adults, step by step with spoken instructions: Timed Up and
  Go, chair stands, standing balance, a 4-metre walk and more. Every cut-off is shown with its published source.
- **Records.** Your videos and results over months and years, compared with your own earlier self, and a report for
  your doctor as PDF, FHIR R4 or CSV.

<p align="center">
  <img src=".github/readme/follow.jpg" width="49%" alt="Following a 3D figure, with the front camera showing you beside it">
  <img src=".github/readme/tracking.jpg" width="49%" alt="A filmed neck rotation with its head-turn curve, tracked in 3D">
</p>
<p align="center">
  <img src=".github/readme/hand.jpg" width="49%" alt="Choosing with a raised hand: the live pose follows the wrist, a ring fills on the choice">
  <img src=".github/readme/library.jpg" width="49%" alt="Six exercises from the library, each with the measure it is filmed for">
</p>

## Set up with a TV

1. **Your TV is the screen:** Screen Mirroring or a cable.
2. **Your iPhone is the eye:** upright on a stand in front of the TV, back camera towards you.
3. **Stand about 2 m from the phone.** For upper-body exercises you can sit at a table, about 1 m away.
4. **Your hand is the remote:** raise it a little, move it towards a choice, hold it until the ring is full.

Filming and choosing by hand are experimental and stay off until you turn on *Settings › Recorded exercise*.

## How it works

- **While you exercise.** A small YOLO pose model (yolo26n-pose) follows your wrists live, so you can choose by
  hand. It is switched off while an exercise plays, so raising your arms never skips anything, and it follows only
  the person being filmed.
- **After you film, when you ask.** InstantHMR reconstructs your body in 3D from the video, on the phone
  (*Records › Videos to analyse*). Each exercise is measured on the movement it is about: 12 measures in all, such
  as a head turn against the shoulders or how high each arm rose. Zero is your own start position, the number is the
  middle of your demonstrations, and anything under 5° or 1 cm reads "no clear movement".
- **Checks.** Only values measured the standard way are compared with cut-offs or scored. The video's own estimates
  are labelled experimental and shown beside them.

## Privacy

No account and no cloud service. Videos, results and questionnaires stay on the iPhone and leave it only when you
share them. Read the [privacy policy](https://seesaw-earth.github.io/MoveYears/privacy.html).

## Not a medical device

MoveYears does not diagnose. The video measures are experimental estimates: not checked against a goniometer or a
motion-capture system, never scored and never compared with a norm. The exercise animations are teaching
prototypes, not a prescription.

## Build from source

1. Open `MoveWell.xcodeproj` in the current Xcode (iOS 17 or later). The project, target and module keep the
   working name *MoveWell*; everything a person sees says MoveYears.
2. Let Xcode resolve the `UltralyticsYOLO` package (8.9.15).
3. Choose your team under *Signing & Capabilities* and change the bundle ID `com.ziqingshi.moveyears` to one of
   your own.
4. Build and run on an iPhone.

### Models

No model is stored in this repository. Each one has a pinned source and licence in
[`MODEL_PROVENANCE.md`](MODEL_PROVENANCE.md).

| Model | Used for | How it gets into the app | Without it |
|---|---|---|---|
| YOLO26l-pose (Ultralytics, AGPL-3.0) | 2D pose in the video analysis | The *Bundle YOLO Pose Model* build phase downloads the official release and checks its SHA-256 | The build stops |
| InstantHMR Medium and MHR (weights: Meta SAM License; code: Apache-2.0) | The 3D body, the 3D figure and the exercise measures | Convert them as in [`INSTANTHMR.md`](INSTANTHMR.md); a build phase compiles them from `~/Downloads/coreml` | A development build analyses in 2D with YOLO26l-pose; an archive stops |
| yolo26n-pose (Ultralytics, AGPL-3.0) | The live view: choosing by hand, the setup check | Export it as in `MODEL_PROVENANCE.md` and put it in `MoveWell/Live/Models/` | The app uses Apple Vision's body pose |

<details>
<summary><b>Checks in detail</b>: programmes, tests and standards</summary>

| Program | Contents | Standards |
|---|---|---|
| Falls risk check | 3 key questions → if needed, severity questions, FRAIL and a timed walk or TUG | World Falls Guidelines 2022 = WS/T 887—2026; CDC STEADI |
| Strength and mobility | Balance (4 stances), 4 m walk ×2, five chair stands → SPPB 0–12 | SPPB (Guralnik 1994), WS/T 888—2026 categories, EWGSOP2 / AWGS 2019 ≤8 / ≤9 |
| Muscle health | SARC-F (+ calf → SARC-CalF), five chair stands, grip | AWGS 2019 (Asia) or EWGSOP2 (elsewhere); WHO ICOPE chair-rise screen |
| Single tests | TUG, 5×STS, 30 s chair stand, balance, 4 m walk, tremor | STEADI, Bohannon norms, Rikli & Jones table |
| Abilities | 12 everyday abilities in the usual order of loss, from stairs to bathing | Hierarchy-of-loss studies; Katz ADL; WS/T 888 screening question |
| Report | Who / how / result / every reference with source / change vs MDC & MCID / video estimate apart | LOINC where a code exists (FHIR R4 Observation bundle) |

**Standard method first.** Only values measured the standard way — the helper's timer, a count, a confirmed 10-second hold — are compared with cut-offs or combined into a risk level or score. The video's own estimates (chair-stand times, TUG phases, sway, gait speed, cadence, arm swing, tremor frequency) are shown labelled *experimental* next to the standard value and checked against it; they never score in the public build (`MoveWell/App/DisplayPolicy.swift`, `videoEstimatesScore = false`). A research build for a consented validation study can define `MOVEWELL_RESEARCH`; `Checks/static-check.py` fails if the shared project does.

**Safety first.** Every test starts with five safety questions (chest pain or dizziness today, a recent fall, needing help to stand, pain, recent surgery); a "yes" stops the test and explains why. Guidelines ask for someone to stand by, so the helper mode is the default; alone mode keeps a support within reach and gives only the video estimate. A *When to get help* page lists emergency signs (stroke, chest pain, head injury after a fall, hip fracture signs), what to see a doctor about soon, how to get up after a fall, and lets a recording be marked for the doctor. It never depends on any result.

**For older eyes and hands.** Large type that follows Dynamic Type, 44–60 pt targets, a large on-screen timer, spoken instructions and "Ready… Go!" through the speaker even on silent (`VoiceGuide`), plain-language results with the guideline name and a link to its source.

**Three tabs: Exercise, Checks, Records.** The app opens on Exercise, on today's one thing to start (the pinned
routine, the weekly plan's next session, the last routine, or the way to choose a plan); the library and the person's
own plans and routines are one level down. Checks leads with the three guided checks and folds the single tests, the
questions and the neurological movements into rows that open in place. Records holds the videos and the trends, one
switch apart.

**Exercise tab (daily movement, apart from the checks).** Checks measure; Exercise is for moving every day. 50
movement animations — neck, upper body, trunk; 28 on a chair, 22 standing — from OpenMotionLibrary v0.5, retargeted
from Desk Break (MIT): a cartoon 3D figure you can play, slow down, scrub, turn and zoom, with automatic close-ups of
the head, neck and shoulders, motion guides, the start position, joint markers and simple measurements. They are
procedural teaching prototypes, **not clinically or biomechanically validated and not a prescription**, and the app
says so the first time, at the top of the list and under every exercise. Nothing in the checks or their results
chooses an exercise; the tab records and measures nothing. The person can star exercises (*My
exercises*) and, after following along, stamp the day with what they did (this week's stamps and a month's stamp card,
no streaks, no goals); those marks stay on the device, apart from the
album. *Follow Along* plays one exercise or one of the person's routines (*My routines*: their own lists, order,
demonstrations, pace and rest) as a guided session with spoken cues and rests — by default with the person shown live
beside the figure by the front camera, their skeleton over the picture (shown only, never recorded or kept) — where every exercise
starts with the person's tap and only they mark what they did; with *Keep going by itself* (the person's choice for
several exercises in a row) only the first one waits, and each later one begins when the rest before it has counted
down. *This week's plan* offers sample plans by the week (lists of library exercises, the same for everyone, not a
prescription) or one's own; a session counts when the person stamps it. With the experimental *Recorded exercise* on,
a session can be filmed, one video per exercise; afterwards each video's time is labelled (get ready, each
demonstration) and the exercise's own movement is estimated from the 3D track — the angle of a head turn, an arm
raise, a trunk lean — per demonstration and day by day (*Movement trends*): experimental video estimates with no
norm and no score, never in the report for the doctor. *Coaching* (on unless turned off) adds how each movement goes
and a reminder now and then: words written for MoveYears, the same for everyone, not based on the camera. The
optional neurological tests are recorded, never scored: each recording's card and *Movement record* say what the
video measured on the right and the left side (touches, time, how close, how steady, the elbow's range), by date.
A video that shows only the upper body reports nothing about the legs, and its 3D figure is drawn seated. The tab works before a profile is made. One web view, made when an exercise is first opened, draws only while an exercise is on screen and something
moves. `motions.json` is the one copy of the motion data (`Research/exercise-library`).

**Where cut-offs live.** `MoveWell/Assessment/Resources/standards.json` — every number with its framework, operator, sex where relevant, and source (DOI/URL). The Swift module `MoveWell/Assessment` (Foundation only; also built as the `AssessmentKit` Swift package target) reads it, scores questionnaires and SPPB, stratifies falls risk, follows the sarcopenia pathways, and computes the video estimates from 3D or 2D pose tracks. `Research/elder-assessment` is the Python reference it is checked against.

</details>

<details>
<summary><b>Code map</b></summary>

- `MoveWell/Assessment/` — standards, scoring, body series and video measures (pure Swift, Foundation only).
- `MoveWell/Features/Checks/` — the Checks tab (`ChecksHomeView`: the guided checks first, in one line each; then the video tests as tiles and the questionnaires as small icons with how long ago, each group folded into a row that opens in place), one test's page (`TestHubView`), test runner (`TestRunView`), a test from a video chosen in Photos (`ImportTestView`), programs (`CheckFlows`), questionnaires, result screens, abilities, Progress tab, report (`ClinicianReport`), help page, profile, voice guide.
- `MoveWell/Models/Person.swift`, `Models/Checks.swift` — the profile and the check records (stored in the album JSON).
- `MoveWell/Services/LocalStore+Checks.swift`, `Services/AssessmentPipeline.swift` — saving tests with their recording; turning pose tracks into body series and estimates after the analysis.
- Recording, import, pose analysis, review player, 3D figure, export: MoveGrow's code (`Features/Recording`, `Features/Review`, `Features/Pose`, `Services/VideoAnalyzer.swift`, `Services/LocalStore+Analysis.swift`, `InstantHMR/`). See `INSTANTHMR.md`.
- `MoveWell/Features/Exercise/` — the Exercise tab: today, the library and the person's plans and routines (`ExerciseViews`, `ExerciseToday`, `ExerciseLibrary`), the shared 3D
  viewer (`ExerciseViewer`, a web view on `Library/exercise-library.html`, given `Library/motions.json`), Follow
  Along (`FollowAlong` — the timeline and state machine, Foundation only —, `FollowAlongSession`, `FollowAlongViews`)
  and My routines (`ExerciseRoutines`, `RoutineViews`), the weekly plans (`ExercisePlans`, `PlanViews`). Tools,
  provenance and the browser preview: `Research/exercise-library`.
- `MoveWell/Features/RecordedExercise/`, `MoveWell/Interaction/` — the recorded exercise (experimental): the session
  (`RecordedExerciseSession`), its recorder (`ExerciseRecorder`, Foundation only) and choosing with a hand
  (`PoseInteraction`, Foundation only). `MoveWell/ExerciseAnalysis/` (Foundation only) — each exercise's own measures
  from the 3D track, the labels of a video's time and the trends; `MoveWell/Features/ExerciseReview/` — the movement
  card under a recorded video and *Movement trends*.
- `MoveWell/Features/CheckReview/`, `MoveWell/Assessment/NeuroTracks.swift`, `MoveWell/Features/Checks/NeuroTimeline.swift`
  — the card under a neurological test's video (its time labelled with what the app said, the numbers right and left,
  the curves of the arm, hand and foot tests with a dot for every movement counted) and the tests by date. `MoveWell/Motor/BodyCoverage.swift`, `MoveWell/InstantHMR/HMRSeated.swift`
  — what the camera had in the picture, and the figure drawn seated when the legs were not filmed.
  `MoveWell/Features/Album/` — the videos arranged by date, training plan (then exercise) or exercise, then by day
  or month.
  `MoveWell/App/UX/RootTabs.swift`, `MoveWell/Features/Dashboard/RecordsTab.swift` — the three tabs, and Records
  (the videos and the trends, one switch apart). `MoveWell/App/UX/FoldedGroup.swift` — a group folded into one row.
  `MoveWell/Features/Exercise/ExerciseCoach.swift` — the coach's words for each movement.
- `MoveWell/Protocol/` — ProtocolKit (also a package target; Foundation only): compiled protocol definitions, their
  validator, the pure reducer, the journal and recovery, publication and the execution manifest
  (`PROTOCOL_RUNTIME.md`). `ProtocolLibrary/` — the protocols' YAML sources, registry, JSON Schema and compiler
  (`PROTOCOL_SCHEMA.md`). The first protocol, two-target tapping, runs only in shadow behind a developer flag.
- `MoveWell/Services/AnalysisRequests.swift` (Foundation only) — analysis when asked: a video is analysed when the
  person asks for it or for its day (*Records › Videos to analyse*), not because it was saved; *Settings › Analysis ›
  Analyse new videos automatically* brings the earlier behaviour back. The gate is one line of the queue
  (`LocalStore.nextStep`).
- `MoveWell/Exchange/` (Foundation only), `MoveWell/Features/Exchange/` — the export for the Mac: several days of the
  training diary and their videos as one folder (`EXCHANGE_FORMAT.md`, the contract; `Scripts/read-exchange.py`, a
  reader that shares no code with the app). The Mac version that will read it is in preparation.
- `DATA_RECOVERY_CONTRACT.md` — what is promised about not losing recordings, analyses and results, and how it is checked.
- `MoveWell/Motor/` — MoveGrow's infant movement rule engine. It describes infants, so it does not run in the public MoveYears build (`LocalStore.ruleBook` is nil there); it is kept as a library and for research builds.

</details>

<details>
<summary><b>Running the checks</b></summary>

```bash
python3 Checks/static-check.py      # structure, privacy, standards sources, l10n (EN/简体中文/ES), Python reference tests
swift test -c release               # AssessmentKit == Python reference (30 pose fixtures + 107 scoring cases); MotorKit parity
bash Checks/linux/run.sh            # unit, exercise and reliability checks, pipeline, analysis queue (stand-ins, no Xcode)
bash Checks/linux/session-sim.sh    # the recorded exercise's session run in real time against a simulated camera (about 90 s)
bash Checks/linux/review-ui-typecheck.sh   # the card under a test's video, the tests by date, the arranged album (stand-ins, real models)
bash Checks/linux/voice-typecheck.sh       # the App Intents and their App Shortcuts against a stand-in for App Intents
python3 Checks/contrast-check.py    # contrast, and the colours apart under simulated colour vision deficiency
python3 Scripts/read-exchange.py "<folder>"   # reads and verifies an export for the Mac (EXCHANGE_FORMAT.md)
# On Linux with Swift 6.0.3, run the Swift checks through the check copy, e.g.
#   bash Checks/linux/in-check-copy.sh Checks/linux/run.sh · … Checks/linux/swift-test.sh
bash Checks/check-on-mac.sh         # full iOS build on macOS
python3 Research/elder-assessment/tests/test_scoring.py   # scoring against published tables
python3 Research/elder-assessment/tests/test_measures.py  # video measures on synthetic movers (3D and 2D)
python3 Research/elder-assessment/tools/make_fixtures.py  # regenerate the Swift parity fixtures
```

</details>

## Documentation

| Document | What it covers |
|---|---|
| [`MOVEWELL_SPEC.md`](MOVEWELL_SPEC.md) | The clinical requirements and the reasoning behind them (Chinese) |
| [`VALIDATION.md`](VALIDATION.md) | What has and has not been verified |
| [`MODEL_PROVENANCE.md`](MODEL_PROVENANCE.md), [`INSTANTHMR.md`](INSTANTHMR.md) | Where each model comes from and how it is built in |
| [`PROTOCOL_SCHEMA.md`](PROTOCOL_SCHEMA.md), [`PROTOCOL_RUNTIME.md`](PROTOCOL_RUNTIME.md) | How test protocols are written, compiled and run |
| [`EXCHANGE_FORMAT.md`](EXCHANGE_FORMAT.md) | The export folder for the Mac version in preparation |
| [`DATA_RECOVERY_CONTRACT.md`](DATA_RECOVERY_CONTRACT.md) | What is promised about not losing recordings, analyses and results |
| [`CHANGES.md`](CHANGES.md) | What changed, round by round |
| [`CONTRIBUTING.md`](CONTRIBUTING.md), [`SECURITY.md`](SECURITY.md) | How to contribute and how to report a security issue |

## Licence

MoveYears is free software under the [GNU Affero General Public License v3.0](LICENSE), so that the complete
application source is available on terms compatible with the Ultralytics YOLO path. Third-party code, models and
the clinical instruments are listed in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md); see also
[`LICENSE_COMPATIBILITY_NOTE.md`](LICENSE_COMPATIBILITY_NOTE.md).

## Acknowledgements

The exercise library is adapted from [Desk Break](https://github.com/shlomorsh/desk-break) by Shlomy Reshef (MIT).
The 3D body comes from [InstantHMR](https://github.com/Naturalpad-studio/InstantHMR) and Meta's
[MHR](https://github.com/facebookresearch/MHR); 2D pose from [Ultralytics YOLO](https://github.com/ultralytics/yolo-ios-app).
MoveYears is built on MoveGrow, a baby-movement journal by the same author.

Copyright © 2026 Ziqing Shi.
