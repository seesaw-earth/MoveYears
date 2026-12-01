# MoveYears · 常动 1.0 — a personal movement intelligence platform

**Understand how you move. Keep doing what you love.** · 了解自己的运动能力，继续做自己喜欢的事情。

**MoveYears · 常动** helps an adult of any age understand how they move and how that changes over the years. It has three
parts, each with its own colour and symbol on every screen: **Exercise** (vermilion) — fifty movements to follow with a
3D figure, weekly plans and a stamp on each day moved; **Checks** (indigo) — the standard movement tests clinics use
with older adults; **Records** (teal) — the videos and the results over time. Seven Siri shortcuts open a part of the
app by voice.

> **The name.** The product was named MoveYears · 常动 on 2026-11-29. `MoveWell` was the working name and remains where
> it is what the app is to Xcode and to its own files — the Xcode project, target and module, the data folder —
> and in the documents written before that date. The bundle identifier is `com.ziqingshi.moveyears` and the
> repository and its pages are `seesaw-earth/MoveYears` (both changed the same day, before the first upload). Everything a person reads in the app says MoveYears, or 常动 in Chinese (`MoveWell/App/Brand.swift`).

**MoveYears** guides the standard movement tests that clinics use with older adults, at home, on an iPhone: Timed Up and Go, five chair stands, the 30-second chair stand, the four-stage balance test, a 4-metre walk and a tremor recording, plus seven optional neurological movement tests recorded for the doctor and never scored (arm drift and finger-to-nose, hand and foot movements, two-target tapping and spiral drawing on the touchscreen, a ten-step heel-to-toe walk, toe and heel walking), a mode for doing the tests on one's own with the phone on a stand and a TV as the screen (only the tests that are safe alone; timed tests checked frame by frame by a person before they count), the falls questions, FRAIL, SARC-F, grip and calf measurements and a ladder of twelve everyday abilities. It compares each result with the published guidelines it comes from, shows the source of every cut-off, judges changes against each test's measurement error, and prepares a report for the doctor (PDF, FHIR R4, CSV).

It is free and open source, made for the general public — the person, a family member or friend, or a health professional doing a home visit — and built to the standards a clinician would expect: protocols, cut-offs and wording follow the original instruments.

MoveYears is built on **MoveGrow** (a baby-movement journal by the same author): the recorder, the on-device 3D pose pipeline (InstantHMR / YOLO26l-pose), the analysis queue and the localisation system are MoveGrow's. Copyright © 2026 Ziqing Shi.

The clinical requirements and the reasoning behind them are in **`MOVEWELL_SPEC.md`** (Chinese). What has and has not been verified is in **`VALIDATION.md`**.

## License

AGPL-3.0 — see `LICENSE`, `THIRD_PARTY_NOTICES.md` and `LICENSE_COMPATIBILITY_NOTE.md`. The app uses the official `UltralyticsYOLO` Swift package (8.9.15) and the YOLO26l-pose Core ML model under the AGPL path.

## What the app does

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

## Code map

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

## Open in Xcode

1. Open `MoveWell.xcodeproj` in the current Xcode (iOS 17 deployment target).
2. Let Xcode resolve `UltralyticsYOLO` 8.9.15.
3. Choose your team under Signing & Capabilities.
4. Register the bundle ID `com.ziqingshi.moveyears` for your team (see `APP_STORE_SUBMISSION.md`).
5. Build. The *Bundle YOLO Pose Model* phase downloads the pinned model on the Mac, checks its SHA-256, compiles it and bundles it; InstantHMR models are bundled when present (`INSTANTHMR.md`).

> **Built in Xcode, not yet tested on a device.** A Debug build for a device passed in Xcode 27.2 (iOS 27.2 SDK) on 2026-11-26 with no errors; its three warnings are fixed in this tree. The Foundation-only core (assessment, pose pipeline, analysis queue, storage, Follow Along's timeline) also passes its checks with Swift 6.0.3 on Linux against stand-ins for Apple's frameworks. Nothing has been run on a simulator or a device yet. See `VALIDATION.md` and `IMPLEMENTATION_CHECKLIST.md`.

## App identity

MoveYears is a **new app**, separate from MoveGrow (different users, different data):

- Display name **MoveYears** · App Store name *MoveYears: Movement & Mobility* · version **1.0**, build 2 · Health & Fitness
- Bundle ID `com.ziqingshi.moveyears`; background tasks `com.ziqingshi.moveyears.analysis` / `.continued.*`
- Xcode project `MoveWell.xcodeproj`, target, scheme and module **MoveWell**; app folder `MoveWell/`
- Repository `https://github.com/seesaw-earth/MoveYears` (to create — see `PUBLISH_GITHUB.md`); website, privacy and
  support pages from `docs/` at `https://seesaw-earth.github.io/MoveYears/`
- Data folder on the phone: Application Support/MoveYears (excluded from backup)
- App icon: a person walking on a ground line over MoveYears's sage green (`Scripts/make-app-icon.py` redraws it)

Stored data formats inherited from MoveGrow keep their identifiers (`movegrow.pose.binary`, `movegrow.hmr3d`, the
`.mgpose` extension) so older files, the pose tools and the fixtures stay compatible. The research builds' check
export is `movewell.check-results/2` (was `movegrow.check-results/1`). Every durable format and its version:
`IMPLEMENTATION_CHECKLIST.md`.

In the data folder, `album.json` is the index; each recording has its video and derived files (pose tracks, hand
track, poster frame). While a video is analysed again, its earlier analysis waits in `previous/<id>/` with a small
journal, and goes once the new analysis is saved (or comes back if it fails).

## Checks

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

## Positioning

MoveYears is not a medical device and does not diagnose. It guides standard tests, compares results with published guidelines and helps people know when to talk to a doctor. Questionnaire wording is MoveYears's own rendering of FRAIL and SARC-F; for clinical or research use, replace it with the validated translations for each language (see `VALIDATION.md`).
