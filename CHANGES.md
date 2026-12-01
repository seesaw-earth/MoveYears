# MoveWell 1.0 — a new app for older adults (built on MoveGrow)

MoveGrow, a baby-movement journal, becomes **MoveWell**, a tool for the standard movement tests used with older adults.
The recorder, pose pipeline (InstantHMR / YOLO26l-pose), analysis queue, review player, export and localisation stay;
everything about babies goes. Requirements and reasoning: `MOVEWELL_SPEC.md`; status: `VALIDATION.md`.

- **Assessment module** (`MoveWell/Assessment`, also the `AssessmentKit` package target; Foundation only).
  `standards.json` holds every cut-off, table and reference value with its source: World Falls Guidelines 2022,
  WS/T 887—2026 and WS/T 888—2026, CDC STEADI (TUG, 30 s chair stand, 4-stage balance), SPPB, EWGSOP2, AWGS 2019,
  WHO ICOPE, FRAIL, SARC-F / SARC-CalF, Bohannon TUG and gait-speed norms, MCID/MDC for change, LOINC codes.
  `Scoring.swift` (SPPB, FRAIL, SARC-F, falls stratification, sarcopenia pathways, ICOPE, change vs measurement
  error) and `Measures.swift` (video estimates for chair stands, TUG phases, balance holds and sway, 4 m walk,
  cadence, arm swing, tremor frequency, from 3D or 2D tracks) mirror a Python reference
  (`Research/elder-assessment`, tested against the published tables and synthetic movers); parity fixtures in
  `Tests/AssessmentKitTests`.
- **Checks tab**: three programs — Falls risk check, Strength and mobility (SPPB), Muscle health — single tests
  (TUG, five chair stands, 30 s chair stand, balance, 4 m walk, tremor recording) and questionnaires / measurements
  (falls questions, FRAIL, SARC-F, grip, calf). Every test begins with five safety questions; a helper (family,
  friend or professional) times it with a large Stop button, as with a stopwatch; spoken instructions and
  "Ready… Go!" play even on silent. The recording is kept with the result.
- **Standard method first.** Only the helper's time, a count or a confirmed hold is compared with cut-offs; video
  estimates are shown as *experimental* next to it and never scored in the public build
  (`DisplayPolicy.videoEstimatesScore`). Chair stands done with the arms are kept but compared with nothing.
- **Results** show the value, every reference with its source chip, age-and-sex averages (labelled as averages,
  not cut-offs), the change since last time judged against MDC / MCID, and what the helper noticed (STEADI gait
  checklist).
- **Abilities** — twelve everyday abilities in the usual order of loss (stairs → bathing), with a warning when the
  order is unusual or several become hard within three months, and WS/T 888's 400 m / 10-step screening question.
- **Progress** tab: trends for each test with reference lines; standard and video-only results drawn differently.
- **Report for the doctor**: A4 PDF (paginated), FHIR R4 Observation bundle (LOINC where a code exists) and CSV,
  with or without the name. Nothing is sent by the app.
- **When to get help**: emergency signs (stroke, chest pain, head injury on blood thinners, hip-fracture signs,
  fainting), what needs a doctor soon, what to mention at a check-up, how to get up after a fall; mark a recording
  for the doctor. Independent of every result.
- **Profile**: name, birth date, sex, height, usual walking aid, reference standards (Asia: AWGS 2019 / WS/T;
  International: EWGSOP2 / STEADI; automatic from the language).
- **Removed** (infant-specific): baby profile and corrected age, milestone classifier and suggestions, Story tab
  (films, firsts, records, month cards, then-and-now), the concern page, the baby onboarding art. MoveGrow's infant
  rule engine (`Motor/`) no longer runs in the public build; it remains for research builds.
- **Adapted**: onboarding (four pages, SF Symbols), recording tips and camera guidance for adults, positions
  (lying on the back / front, with help, sitting, standing, walking), the 3D figure with adult proportions and plain
  clothing, export names and watermarks ("MoveWell"), dates without "days old" ages.
- **Localisation**: 615 new texts in English, 简体中文 and Español (formal *usted*), 236 unused texts removed.
- **A new app, fully renamed.** Bundle ID `com.ziqingshi.movewell` (background tasks
  `com.ziqingshi.movewell.analysis` / `.continued.*`), version 1.0 (1), category Health & Fitness; Xcode project,
  target, scheme, module and app folder `MoveWell`; app type `MoveWellApp`; research flag `MOVEWELL_RESEARCH`;
  data folder Application Support/MoveWell (MoveGrow's "LittleMoves" migration removed); repository and pages
  `seesaw-earth/MoveWell` (the publish script refuses to push to MoveGrow's remote); permission prompts, export
  names and watermarks "MoveWell". The 3D renderer is now `BodyFigure` and the Activity card figure stands.
  New app icon: a person walking on a ground line over sage green (`Scripts/make-app-icon.py`). MoveGrow's
  preview images and onboarding-art tooling removed. Data-format identifiers (`movegrow.pose.binary`,
  `movegrow.hmr3d`, `movegrow.check-results/1`, `.mgpose`) are kept for compatibility.
- **Video estimates for the Senior Fitness Test items** (assessment module only; no screens yet): 30 s arm curl
  (full curls, the halfway rule at 30 s, a swinging upper arm flagged), 2 min step (right-knee lifts reaching the
  target, lifts short of it, pauses), chair sit-and-reach (best held reach with the knee straight, two trials,
  knee bending and an unheld reach flagged; 3D only, to InstantHMR's middle fingertips, measured along the leg).
  The TUG now counts the steps of its turn, and the chair stands report how far and fast the hips rise. The body
  series carries the middle fingertips. No gravity is used: up comes from the body, so the phone's tilt does not
  matter. Python reference and Swift port, with 22 parity fixtures (three on a tilted camera). Experimental and
  never scored, like the other video estimates.
- **Senior Fitness Test screens**: the 30 s arm curl (arm and weight, 2.3 / 3.6 kg), the 2 min step (Go, "one
  minute has passed", "thirty seconds left", Stop; only the right knee counts) and the chair sit-and-reach (side,
  two ruler trials to 0.5 cm, the better one is the result) can be filmed or imported, counted or measured by a
  helper, and appear in results, progress and the clinician report (method, side, weight, trials, the video
  estimate beside the helper's number). Results show where the number falls against the SFT averages for the age
  and sex (below, within or above the middle half), and are never turned into a risk label.
- **TUG and 4 m walk filmed in landscape**, so the chair, the turn and both lines fit in the picture. The phone's
  own orientation (the Camera app's `RotationCoordinator`) only decides which way the video is stored; no
  measurement uses it. Recording waits until the phone is on its side. Other tests stay in portrait.
- **Localisation**: 94 more texts in three languages (1,171 in all); the two old TUG / walk camera texts removed.
- **Conservative additions (stage 4b).** Each gated, and the harder ones only after the easier:
  - **Standing on one foot, on each foot** (balance positions 4 and 5, named by the standing leg): only after the
    heel-to-toe position was held for 10 s, and never on one's own (the test then ends after heel-to-toe). Both feet
    are tried even if the first is not held. The video checks that the foot asked for is the one lifted. Older
    records with one "single_leg" position still show as before.
  - **TUG while naming animals** (UDDGait dual-task TUG, Åhman 2020): only after an ordinary TUG the same day,
    timed by a helper, in 15 s or less without a walking aid; never alone. Records the time, the difference from
    the ordinary TUG and, if the helper counted, the different animals named (the video has no sound). Recorded for
    the doctor: no cut-off, no change rule, no cognitive label, not charted.
  - **Turn on the spot** (TURN 180, Gamerman 2019): to the right, then back to the left; the helper taps Turned
    and counts the steps. Two extra safety questions (dizziness in the past month, needing support to stand); never
    alone. Recorded, not scored. Video estimate: direction, steps and time of each turn (3D).
  - **Back scratch** (Senior Fitness Test): ruler, two trials after two practice tries, the hand over the shoulder
    recorded; shoulder pain or surgery and needing support to stand stop it. Compared with the SFT norms (US;
    urban China, Zhao 2021) like the other SFT items. Video estimate: overlap or gap of the middle fingertips along
    the body's up axis (3D, experimental: the hands are often hidden).
  - The sit-and-reach video estimate now takes the better of the last two reaches when practice reaches were
    filmed too.
  - FHIR export adds the dual-task difference and animals, each turn's steps and time, and the tandem and one-leg
    hold times; CSV and the PDF report carry them in the method text.
  - Python reference and Swift port with 8 more parity fixtures (30 in all) and 4 more scoring cases (95);
    `static-check.py` guards the gates and that the record-only measures stay unscored. 83 more texts in three
    languages (1,250 in all).
- **Stage 4c: muscle power, chair-stand norms, AWGS 2025.**
  - **Sit-to-stand muscle power** (Alcazar equation): the profile takes the body weight; five and 30 s chair stands
    can record the measured seat height and the day's weight. The result shows relative and absolute power, the
    low-power lines (five stands: men ≤ 2.5, women ≤ 1.9 W/kg, Baltasar-Fernández 2021; 30 s: men < 2.6, women
    < 2.1 W/kg, Alcazar 2021) and, for the 30 s test, the change against the minimal important difference by sex.
    Not computed without a measured seat height or when the arms were needed. In the report, FHIR and CSV.
  - **30 s chair stand**: besides STEADI's below-average line, where the count falls against the middle half for
    the age and sex (US normal ranges, or the urban Chinese percentiles in Asia).
  - **AWGS 2025 as an option in Asia** (AWGS 2019 stays the default): possible sarcopenia by grip strength alone,
    with thresholds for 50–64 and 65 and over; a positive screen without low grip is "at risk"; gait speed, five
    chair stands and the SPPB listed as outcomes only. Reference lines filtered by age, and AWGS 2025's shown only
    when chosen. The finger-ring (Yubi-wakka) self-test can stand in for the tape under AWGS 2025.
  - Python reference and Swift port; 12 more scoring cases (107). 47 more texts in three languages (1,296).
- **3D guide to every test, in the app** (`Features/Checks/TestGuideView.swift`, page
  `Features/Checks/Guide/test-guide.html`). The test-guide prototype now ships: a faceless figure acts out each of
  the twelve video tests in a room (Movement), shows what to prepare, the safety conditions, where the phone goes
  with its field of view and *what the phone will see* (Setup), and the right way beside a common mistake (Key
  points). Opened from each test's page (*See how it is done*) and from the setup step of a running test (*See how
  it is done*, *Show where the phone goes*). It follows the app's language, light or dark appearance and text size,
  runs offline in a web view that stores nothing, follows no link and loads nothing (the page's
  Content-Security-Policy allows no network). Spanish added to the page (it had Chinese and English). The page
  was brought in line with the app's protocols: turn on the spot to the right first, feet a little apart, the last
  step that brings the feet together counted and *Turned* tapped; one-foot standing on the right foot first, with
  someone standing by, both feet tried; the animals of the dual-task TUG counted while listening (the video has no
  sound); the back-scratch phone at shoulder height 2–3 m behind and to one side; the app's button names. Four
  new texts in three languages (1,300 in all). `static-check.py` checks the page has exactly the app's video tests,
  Spanish, and no network loads.
- **Background analysis you can see and steer** (`Services/LocalStore+Background.swift`, `AnalysisNotifier.swift`,
  the processing panel in `Features/Processing/ProcessingViews.swift`). The queue, checkpoints and the time iOS gives
  (continued processing with a Live Activity on iOS 26, the charging-time task) were already there; around them:
  - **Processing panel** (tap the pill): every video — analysing with its progress, waiting with its place, not
    analysed with Retry, just finished; a test's video opens its result. **Pause analysis** and **Analyse only while
    charging** (both kept across launches; while paused the queue starts nothing and asks iOS for no time; the
    running pass checkpoints). It says plainly what iOS allows in the background.
  - **Notifications, opt-in**: the result screen asks once ("Be told when the video is analysed?"), the panel has the
    switch. One when a batch is analysed while MoveWell is in the background, one if iOS paused it before the end.
    Never a result on the lock screen; local only. The privacy policy says so.
  - **Home status card**, only when there is something to do: paused / waiting for the charger (Continue, Analyse
    now), not analysed (Retry), or new results — test results whose video estimate arrived since they were last
    opened (each opens its result; Got it clears them).
  - **Result screen**: while the video is analysed it says you can go on or leave; **Do it again (trial N)** records
    the same test as the day's next trial (the 4 m walk: *Walk a second time*, the faster counts).
- **Several videos per test** (`Features/Checks/TestSessions.swift`). A day of one test is a session: its videos in
  order (trial 1, 2, …) and the one that counts, by the summaries' own rules (the faster 4 m walk, else the last
  with a standard value). Worked out from the records, so nothing in the album changes.
  - **Tile**: the counted video, a stack chip with the number of videos that day, a ring (and count) while any video
    of the test is analysed, *New*, and a small trend of the latest days' standard values (drawn so that up is always better).
  - **Test page**: the latest day's videos side by side with *Counts* on the counted one and the rule, then earlier
    days with their videos; *Record again* starts the next trial; *Choose videos*.
  - **Several videos from Photos at once** for one test (up to 10): conditions asked once, one result per video dated
    when it was filmed and numbered within its day; a stopwatch value only when one video is chosen.
  - Recording from the home screen or the test page on a day the test was already done is numbered as the next trial.
- **User flows** written down in `MOVEWELL_SPEC.md` §5.1. 69 new texts in three languages, 11 unused removed (1,358).
- **On your own, on a TV (the unattended mode).** One iPhone on a stand is the camera, a TV (AirPlay Screen
  Mirroring or an HDMI adapter) is the screen, nobody stands beside the person. The app does the helper's work:
  the 3D demonstration and spoken instructions, the setup check, waiting for the person to be in place and still,
  "Ready…", a start beep and "Go!", counting, Stop, the next test. The TV screen, the pointing remote, the setup
  check, the live YOLO decoding and the tracker are adapted from Bopstep 2.7 (`MoveWell/Live/`).
  - Only what is safe alone: no dual-task TUG, turn on the spot, heel-to-toe walk or one-foot stance; toe and heel
    walking only as standing on the toes and heels holding the counter (Metro North's alternative). Today's safety
    questions (and the stroke question with the neurological tests) first; green tier (no falls, not unsteady, not
    worried, no walking aid, FRAIL < 3) also gets the 4 m walk, the TUG, the 2-minute step and the back scratch;
    yellow only the tests beside the chair and the counter. A checklist (chair against a wall, counter in reach, clear
    floor, someone told, phone charging; an Apple Watch with Fall Detection suggested) must be ticked to start.
  - Stations: the table (touchscreen tests), the phone upright in front of the chair (seated, then standing), the
    chair at about 1 m (hand movements, 60 fps), the phone on its side by the path (the two lines calibrated by
    standing on them, then two 4 m walks and the TUG).
  - Live events (`Assessment/LiveEvents.swift`, Python reference `elder/live.py`, `tests/test_live.py`, 11 parity
    fixtures): in place and still, seated or standing, full stands (Stop after the fifth), the wrists at the hips
    while standing up, back on the chair (TUG), the heel past the 4 m line, a step out of a balance position, knee
    lifts to mid-thigh, curls, and a possible fall (hips at the floor, lying flat or along the line of sight, or a
    fast drop out of view). YOLO26n-pose at about 15 frames a second, the person followed by a ByteTrack-style
    tracker. They only run the test; the measures come from the video's analysis afterwards.
  - Timing: the five chair stands, the 4 m walk and the TUG are saved "timed from the video, waiting for a check"
    with no standard value. A family member or a health professional checks the start and end frame by frame
    (`TimingReviewView`; for the chair stands also whether the arms were used); then the time counts like a
    stopwatch time, and the report says it was timed from the video and who checked it. Counts (30 s chair stand,
    arm curl, step) are confirmed by the person on the TV; balance holds are timed by the camera, a full 10 s
    confirmed by the person as when testing alone.
  - Start beep: the microphone, if allowed, only listens for the beep's moment on the capture clock (AirPlay delays
    the TV's sound); each slice of sound is checked and dropped, the movie files have no sound track. Otherwise the
    start is the playing time plus the output delay iOS reports.
  - The TV shows the person (mirrored) only while setting up; during a test a dot to look at, the countdown and the
    count, because a mirror changes balance and gait. The pointing remote is off during a test (the arms are part of
    several tests). A possible fall stops the session, asks whether the person is all right and, after a minute,
    keeps sounding an alarm; the phone opens the help page. The app cannot call for help by itself.
  - Settings: own screen on the TV (off: the TV mirrors the phone). Microphone permission text in three languages;
    183 new texts. Home: "Timings to check". Privacy policy, notices and model provenance updated.
- **Neurological movement tests (opt-in, recorded for the doctor, never scored).** Off until *Neurological movement
  tests* is turned on in the profile; for Parkinson's disease, after a stroke, multiple sclerosis, nerve damage in the
  feet, or when a doctor asks. Every one asks first about weakness or numbness on one side, a drooping face, trouble
  speaking or a change in vision that came on suddenly: *yes* stops the test and shows the stroke signs and when to
  call the emergency number. No scale scores, grades or "normal / abnormal"; no MDS-UPDRS, SARA or NIHSS wording.
  - **Arm drift and finger-to-nose** (seated): both arms out, palms up, eyes closed for 20 s (pronator drift; how far
    each arm sinks or rises, in cm or shoulder widths, and how far the palm turns), then 10 s of finger-to-nose with
    each arm (touches, time per touch, closest approach, the shake near the nose; Jaroensri 2017).
  - **Hand movements** (seated, filmed at 60 fps): finger tapping, opening and closing the hand, turning the palm,
    10 s for each hand. Hand points come from Apple Vision (`Services/HandPass.swift`, a new *Tracking the hands*
    step in the queue, `HandTrack` file per video); count, rate, size, rhythm, hesitations and the last 10 s against
    the first.
  - **Foot movements** (seated): toe tapping with the heel down and lifting the whole foot, 10 s each foot (Li 2018).
  - **Two-target tapping** and **spiral drawing** on the touchscreen, phone flat on a table, no camera
    (`TouchTestView.swift`, `TouchMeasures.swift`): 30 s per hand, right first, the writing hand recorded (iMotor,
    Mitsi 2017; set-up kept fixed, Makai-Bölöni 2021) — taps, hits, distance from the centre, finger-down time,
    rhythm, the same circle twice, the decline; a three-turn Archimedean spiral traced with the index finger from the
    middle out (Sisti 2017) — speed, distance from the line, lifts, and a regular 3–12 Hz shake (frequency and size).
    The drawn spirals are kept and shown in the result and the PDF.
  - **Heel-to-toe walk, 10 steps** (Cohen 2018; FGA item 7): a 3 m tape line, 3–5 practice steps, eyes open, no
    walking aid, arms crossed if it feels safe (else by the sides, recorded). The helper walks alongside, counts the
    correct steps out of 10 (a gap over about 2 cm, a foot beside the line, holding on or letting go of the arms is
    not correct) and taps Finished. Only after the heel-to-toe stance was held 10 s. Video: steps, heel–toe gaps,
    distance from the line, steps to the side (3D).
  - **Toe and heel walking** (Metro North telehealth neurological examination): stand on the toes (or heels) first and
    walk only if it feels safe; up to 10 steps on the toes away from the phone (filmed from behind), turn, up to 10 on
    the heels back towards it (from the front). The helper counts the steps before a heel (or forefoot) came down and
    which foot. Only after the half-step stance was held 10 s. Video: how high each heel and forefoot rose.
  - **Arm swing** from the walking videos already taken (4 m walk, TUG): each wrist's swing and the asymmetry
    ASA = |45° − arctan(L/R)| / 90° × 100 % (Zifchock; Isaias 2012), the arm nearer the camera noted. Compared only
    with this person's own earlier videos of the same test (up to five): over about 67, comparisons with others are
    not reliable (Muñoz Ospina 2018).
  - InstantHMR body series carries the index fingertips, index and little-finger knuckles (26 joints).
    `standards.json` adds 12 sources and 5 codes (tandem correct steps, toe / heel walk steps, two-target taps per
    hand). Clinician report, FHIR and CSV carry every measure with the method; the 3D guide acts out all seven.
  - Python reference (`elder/neuro.py`, `elder/touch.py`, synthetic movers, `tests/test_neuro.py`) and Swift port;
    11 more parity fixtures (41 in all). `static-check.py` guards that the tests stay opt-in, unscored, behind the
    stroke question and their gates, with a helper for the walks. 255 new texts in three languages (1,612 in all).
- **Exercise tab (2026-11-26): daily movement, beside the checks and apart from them.** The tab bar becomes Checks ·
  Exercise · Recordings · Progress, and the app opens on the tab last used.
  - 50 movement animations from OpenMotionLibrary v0.5 (retargeted from Desk Break, MIT, Shlomy Reshef; revision
    8d475aa): neck 10, upper body 33, trunk 7; 28 on a chair, 22 standing. The viewer page is kept as it was — the
    cartoon figure with its depth buffer, play / slow motion / timeline, turning and zooming, the automatic close-ups
    of the head, neck and shoulders, the motion guides, the start position, the joint markers and the measurements.
  - **One copy of the motion data.** The v0.5 page carried its own copy of `motions.json` (identical); the app's page
    (`Features/Exercise/Library/exercise-library.html`) has none: `ExerciseViewer.swift` gives it `motions.json`
    before it runs, and the list reads the same file. `Research/exercise-library/tools/build_preview.py` makes a
    browser preview the same way; `check_library.py` checks the data (three languages, drawable keyframes,
    provenance) and that the page has no copy and loads nothing.
  - **Offline, no models.** The page allows no loads (Content-Security-Policy); the web view stores nothing and opens
    nothing but the page. The tab takes no camera or microphone and loads neither InstantHMR nor YOLO.
  - **Memory and battery.** One web view for the whole app, made only when an exercise is first opened and moved into
    whichever screen shows one; it draws nothing while no exercise is on screen (another tab, the list, the
    background) and is let go when iOS needs memory. The page draws only while something moves (playing, the camera
    gliding, a finger on the figure), at most about 33 times a second, and at 1.5× instead of 2× in Low Power Mode.
  - **Native list**: what these animations are (a sheet the first time, then a line at the top and under each
    exercise), this week's days with exercise, search in any language, seated or standing, body area, *My exercises*
    (starred), then every exercise by area. iPhone: the viewer full screen; iPad: beside the list. The page follows
    the app's language (Spanish added: page words, 50 names, descriptions and cues), light and dark mode, and text
    size; in the app it hides its own header and picker, and on wide screens puts its card beside the figure.
  - **Safety wording**: "Motion prototype · not clinically validated" on every exercise; standing exercises ask for
    something sturdy within reach (v0.5 said "for motion review only"); no phone or filming in its Setup tab.
  - Desk Break's MIT notice in the app (Settings → Open source & licences), `THIRD_PARTY_NOTICES.md` and
    `Research/exercise-library` (with the import report and the v0.5 development scripts, which are not in the app).
  - 33 new texts in three languages (1,831 in all). `static-check.py` guards the separation from the checks, the
    single data copy, no loads, no models, no drawing off screen, the notices, and no script in the app bundle.
- **Follow Along, My routines, exercise without a profile, and unattended results that wait (2026-11-26; P0 of the
  MoveYears interaction PRD).** Exercise is for learning and moving, Checks for measuring: nothing here turns
  exercise into a result, a score or a recommendation.
  - **Follow Along** (`FollowAlong.swift`, `FollowAlongSession.swift`, `FollowAlongViews.swift`): a guided, camera-free
    session of one exercise or a routine. Setup (what to have ready, the safety lines, pace slower / normal, spoken
    cues on or off, and for one exercise how many demonstrations) → *Get ready* → the demonstrations → rest → … →
    the summary. One state machine (idle → preparing → playing → resting / paused → completed / canceled) on one
    monotonic clock drives the figure, the spoken cues and the rests. The animation's loops are *demonstrations*,
    never the person's repetitions. Every exercise starts with the person's *Begin*; a rest ends in *Get ready* for
    the next one, never in movement; *Next* is always shown during a rest, with *+30 s*; Pause / Resume, Skip and End
    work at any time. Interruptions (the app leaving the front, an audio interruption, a TV coming or going) pause and
    silence it; nothing resumes by itself. One ticker at most, cancelled on every pause, skip and end; every
    transition stops speech that is out of date. Its own voice (the tests' `VoiceGuide`, a separate instance, with its
    own on / off); with VoiceOver on, the cue goes to VoiceOver instead; every cue is also on the screen as text. The
    screen stays awake while a session is open. The summary shows how long the animation played and what played of
    each exercise ("demonstrations played: 2 of 3", skipped, stopped); only exercises that played to the end start
    turned on, and nothing is kept until the person taps *Mark as done today* (it adds marks, never removes one).
  - **My routines** (`ExerciseRoutines.swift`, `RoutineViews.swift`): build, name, rename, reorder (drag, or *Move up*
    / *Move down* for VoiceOver), duplicate and delete playlists; demonstrations per exercise, pace and rest between
    exercises; movement and rest time shown apart. Stored as exercise IDs in one JSON document in UserDefaults
    (`exercise.routines`), read with defaults so it survives updates; an unreadable document is kept aside
    (`exercise.routines.unreadable`), never overwritten; an exercise a library update removes is marked and left out
    when playing. No sample routines and no suggestions.
  - **The web view's bridge** (`ExerciseViewer.swift`, `exercise-library.html`): a *follow* mode (the page is only
    the figure; guides, depth and measurements stay) and explicit commands — `select`, `play`, `pause`, `seek`,
    `setRate`, `setMode`, `playback`, `position` — next to `configure` and `setActive`. Follow Along hands the slot a
    `FollowAlongFigure` (exercise, playing, rate, place at a moment of the session's clock); the page is told when
    it changes — at each transition and at the start of every demonstration — and again after a reload. Still one web
    view: a Follow Along screen takes it, and gives it back to the exercise's screen underneath when it closes. Under
    Reduce Motion, explore still starts paused; Follow Along plays when the person taps Begin, and the camera jumps
    instead of gliding.
  - **Exercise without a profile** (`RootView.swift`, `PersonProfileView.swift`): the first profile screen offers
    *Not now: go to the exercises*. Checks, Recordings and Progress then show *Set up a profile* (they compare results
    with values for age and sex). An album that cannot be opened is still shown as such first, never taken for "no
    profile". No permission is asked for exercise.
  - **Accessibility**: Follow Along's buttons are at least 56 points, other new controls at least 44 (the exercise
    screen's *Mark as done today* was 30); text follows the system size, with the layout switching to side by side on
    wide screens and buttons stacking when they do not fit; VoiceOver labels for the figure, the countdown and the
    spoken-cues switch.
  - **Unattended: the person moves on** (`UnattendedSession.swift`, `UnattendedViews.swift`). The result no longer
    advances after 10 s: it waits for *Continue*, *Repeat* or *Finish* (pointed at on the TV, Finish held 1.5 s, or
    tapped on the phone, which now shows them too), with one spoken reminder after a minute. *Finish* shows the
    summary with the tests left for another day. **Interruptions pause**: the app going to the background, an audio
    interruption or the TV disconnecting stops speech and timers; a test being measured stops and is kept as stopped
    (a measurement is never paused and resumed); setup, demonstration and waiting pause; the session waits for
    *Resume* (or *Skip this test*, or End). A TV reconnecting starts nothing. The fall alarm is never paused, and a
    save that finishes during an alarm or a pause no longer replaces it with a result. Start cues, measurement
    clocks, confirmations, gates and the person's timing review are unchanged; pointing is still off while a test
    is measured.
  - 99 new texts in three languages (1,930 in all); the privacy page mentions routines. `static-check.py` guards these
    rules; `Checks/linux/exercise_main.swift` (72 checks of the timeline, the routines and the done marks) runs in
    `Checks/linux/run.sh`; `Checks/linux/exercise-ui-typecheck.sh` type-checks the Exercise tab against stand-ins for
    SwiftUI, UIKit and WebKit; `check_viewer.py` tests the page's Follow Along mode in Chrome.
- **Release reliability (2026-11-26; Phase 0 of the product, performance, reliability and data architecture
  review).** Nothing a person recorded or analysed is lost when storage fails, the app is closed mid-step or an
  analysis is run again. Status of every review item: `IMPLEMENTATION_CHECKLIST.md`.
  - **Album writes are kept until they succeed** (`LocalFiles.swift`). A snapshot that could not be written was
    dropped and only the next change saved it; now it stays pending (a newer one replaces it) and is written again
    after 1, 2, 4 … 60 s. The error is shown once per run of failures. `flushNow()` says whether the album is on disk.
  - **Deleting a recording** (`LocalStore.swift`) erases its files only once the album without it is on disk. If the
    album cannot be written, the files stay and the name stays in `deletedFiles`; the next launch erases them, and
    names whose files are gone are dropped from the list. Launch cleanup now also removes hand tracks (`.hands`) and
    moment pictures (`moment-*.jpg`, older than a minute) that no recording uses.
  - **Analysing again keeps the earlier analysis** (`AnalysisSafekeeping.swift`, `LocalStore+Analysis.swift`).
    *Analyse again* and the automatic re-analysis after an engine update used to delete the pose tracks and results
    before the new pass. Now they are moved to `previous/<id>/` with a small journal (the memory's earlier record,
    the files, *staging → staged → restoring*) and dropped only once the new quick pass is saved. If it fails, they
    are put back (byte for byte) and the person is told; an engine update then does not retry that video by itself
    (`Memory.reanalysisFailedAt`; *Analyse again* clears it). At launch, before any analysis, an interrupted one is
    restored, kept or dropped according to the journal. Every step can run twice; only plain file names are used.
    This is not yet the versioned `AnalysisRun` of Phase 2: one earlier analysis is kept, only while a new one runs.
  - **Research export** (`Exports.swift`, research builds only): `movewell.check-results/2`, with `app` and
    `appVersion`, and a notice that says what the checks are in MoveWell (MoveGrow's experimental infant checks, not
    shown in MoveWell, not for adults). The stored formats keep their identifiers (`movegrow.pose.binary`,
    `movegrow.hmr3d`) so older files open.
  - **Performance signposts** (`Perf.swift`): `OSSignposter` intervals for the album load and writes, model loads
    (YOLO pose, InstantHMR), the quick, detail and hand passes, saving quick results, video export and the exercise
    page load; events for the model prewarm and the start of Follow Along. Local only (Instruments), fixed names,
    nothing personal, nothing logged or sent.
  - The public-build rule (video estimates never scored) now also has a behavioural test.
  - 2 new texts in three languages, 3 changed (1,932 in all). `static-check.py` guards these rules;
    `Checks/linux/reliability_main.swift` (37 checks: failed writes, the journal's recovery rules, crashes while
    setting aside or putting back, the public build) runs in `Checks/linux/run.sh`; the store harness adds a failed
    and a working re-analysis, launch recovery in each state, deletion while the album cannot be written, and the
    new launch cleanup. The harness's charging check no longer hangs on Linux (the battery notification is posted
    from another thread; Linux's Foundation waits for a main-queue observer, Apple's does not).
  - **First Xcode build** (Xcode 27.2, iOS 27.2 SDK, Debug, for a device): no errors. Its three warnings are fixed:
    the recording timer's outer closure names its strong capture of `self` (`CameraController.swift`); the beep's
    pitch is `nonisolated` because the listener reads it on the audio queue — an error in the Swift 6 language mode
    (`StartBeep.swift`); an unused value (`BodyFigure.swift`).
  - **Launch crash fixed** (first run on an iPhone and an iPad: a black screen, a stack overflow on the main thread in
    SwiftUI's `AppSceneDelegate.responds(to:)`). The app delegate (`TVDisplay.swift`) handed back the session's own
    scene configuration for the app's window; it names SwiftUI's own scene delegate, which SwiftUI then wrapped as if
    it were the app's and forwarded to itself without end. It now returns a new configuration with no delegate class
    (the TV's configuration is unchanged); `static-check.py` keeps it that way. The code came with the unattended
    mode and had never run before.
  - **Spoken cues no longer reset the audio category for every sentence** (`VoiceGuide.swift`): it is set only when
    it differs. iOS warned that setting it while the session is active can freeze the screen; the first run showed
    the warning for each cue and short main-thread stalls. Activation itself is unchanged (still on the main thread).
- **Protocol engine, Gates A–C (2026-11-26; *Protocol Engine and Scientific Engineering Improvement Plan*).** The
  plan's P0 source findings fixed first, then ProtocolKit and its first pilot, in shadow. Not built in Xcode yet.
  Status of every item and of the plan's tests T01–T20: `IMPLEMENTATION_CHECKLIST.md`; design: `PROTOCOL_SCHEMA.md`,
  `PROTOCOL_RUNTIME.md`, `DATA_RECOVERY_CONTRACT.md`.
  - **A failed rollback no longer deletes the earlier analysis (R-02).** Setting aside used to move files back with
    `try?` and then remove the folder, so a second failure could delete kept files; a failed album update after
    setting aside did the same. Now a rollback that fails is an error: the journal and every file still aside stay,
    the video is listed as a problem (its page says the earlier analysis is kept safe, with Retry), and nothing
    analyses over it. Journals (version 2) record each kept file's size and SHA-256 and are checked before anything
    moves; putting back first checks every file is available, and treats a file as already back only if its bytes
    match. A kept analysis goes only once verified back and on disk, or when a newer *committed generation*
    (`Memory.analysisGeneration`) with its files exists. Setting aside counts only once the cleared album is on disk
    and the journal says so; otherwise it is undone at once. File operations can be replaced in tests, which fail
    or terminate them at every step.
  - **Unknown is not low risk in the unattended mode (R-03).** A missing FRAIL score counted as 0 points, which could
    open the walks on one's own. The tier now needs every condition known and met; no FRAIL result from the past 90
    days keeps it yellow, and the start screen says so. The walking-aid question is asked (yes / no) unless the
    profile names an aid, and the falls answers are filled in only from a questionnaire answered today.
  - **One gate for every result (R-04).** `CheckSummary.eligible`: an interrupted trial, or one stopped without a
    tester's judgement (an unattended test stopped while it ran, with a partial count), is neither a value nor "not
    able" — kept and shown, never scored, never 0 points. Leaving the app during a test now interrupts it (it used to
    end it like *Finished*, with the elapsed time filled in). Trials carry their sitting (`TestConditions.sessionID`:
    a guided check, a test with its *Do it again* trials, an unattended session); the better of two walks and a guided
    check's SPPB use only that session's trials, and an SPPB put together from separate sittings says so. Older
    records are grouped by day as before. The dual-task TUG keeps the ID of the TUG it follows.
  - **Tapping attempts (R-05).** Each start is an attempt with its own ID (`TapAttempt`), which guards the spoken Go
    and the 30-second timer against arriving for another attempt; the window is locked at Go by the touches' own
    timestamps, and a late timer never lengthens it; a touch down before Stop keeps its real lift time; the circles
    are frozen when the hand starts (a new width or an area they no longer fit in starts it again). The touches and
    the result are saved together: if the touches cannot be saved, the screen offers Try again or keeping the result
    marked as missing its touches.
  - **ProtocolKit (Gate B):** a third package target (`MoveWell/Protocol`, Foundation only): restricted canonical
    JSON and SHA-256, compiled definitions checked at load (graph, guards, safety and publication rules), typed
    events, a pure reducer with the platform's stop path and attempt limits, a write-ahead journal with replay and
    relaunch reconciliation (never a physical effect again), a publication gate and the execution manifest.
    `ProtocolLibrary/` holds the YAML, a measurement and rule registry, a JSON Schema and `compile.py` (strict YAML,
    references, translations, schema, hashes, a lockfile, a data dictionary, a graph and a summary for review;
    `--check` fails on drift). First protocol: `moveyears.assessment.screenTap@0.1.0`, experimental, unscored.
  - **screenTap in shadow (Gate C):** behind `developer.protocolPilot.screenTapShadow` (Debug and research builds
    only), the protocol gets the screen's events and compares each hand with the screen's; it issues nothing and
    changes nothing.
  - Before anything changed, the received tree was committed as it was (branch `protocol-engine`), and the Linux
    checks reproduced their reported results on it (unit 47, exercise 72, reliability 37, pipeline, store 126).
  - 11 new texts in three languages, 1 unused removed (1,942). Checks: reliability 113 (was 37), store 138 (was
    126), protocol harness 24, `swift test` 22 (ProtocolKit 17 and, for the first time, AssessmentKit and MotorKit
    parity, on Linux), compiler 13; `touch-ui-typecheck.sh`; `static-check.py` guards the new rules.
- **Before the first upload: the bundle identifier, and a look at what App Store Connect sends back (2026-11-29).**
  Asked: "is the renaming done? I am about to submit; avoid errors like this one" (ITMS-91109, a file with
  `com.apple.quarantine` in another app's Mac package), then "the bundle ID is to change". Not built in Xcode; the
  new script has not been run on a Mac.
  - **The bundle identifier is `com.ziqingshi.moveyears`** (`…movewell` before; it cannot change once a build is
    uploaded). The background tasks follow it, as a continued task's name must begin with it:
    `com.ziqingshi.moveyears.analysis`, `com.ziqingshi.moveyears.continued.*`, in `Info.plist` and
    `BackgroundWork.swift`. `static-check.py` names the identifier once and holds the three to it; no source file
    names the old one. A build made before this is, to the phone, another app: it stays beside the new one with its
    own data. Still `MoveWell`: the Xcode project, target, scheme and module, the app's bundle name, the data folder,
    the repository and its pages. The Mac app's identifier is changed in a tree that has the Mac app
    (`APP_STORE_SUBMISSION.md` › *The Mac app*).
  - **`Scripts/appstore-preflight.py`**: `source` removes the download quarantine from the tree and the model folder
    before a build and looks at the icon and the app's folders; `archive` reads the app inside an archive for what
    comes back by e-mail after an upload — the quarantine, a missing purpose text or required-reason entry, an old
    SDK, a simulator build, another identifier than the project's, models missing, files that are not part of an app,
    a Mac app with no category or sandbox. The iPhone app already removed the quarantine in its last build phase;
    the Mac project has no script phase, so there this is what removes it. `Checks/appstore-preflight-check.py`
    builds stand-in apps from this tree's own settings and refuses 50 damaged ones, each for its reason.
  - Corrected in `APP_STORE_SUBMISSION.md` and `README.md`: the target, scheme and module are *MoveWell* (the
    renaming round had written MoveYears), the archive to look at is `MoveWell.app`, and the App Store name is the
    one in `APP_STORE_METADATA.md`.
  - **The repository and its pages are `seesaw-earth/MoveYears`** ("the website's name should be MoveYears"): the
    three links in Settings (privacy policy, support, source code), the pages' own links, the policy, the publishing
    script and the store's addresses. `static-check.py` holds them to one address. Not published yet: neither address
    answered. `Scripts/publish-github.sh` now publishes the commit as `main` whatever branch the tree is on (Pages is
    served from `main`); it has not been run.
  - **Build 2.** The build number rises with every upload, and an archive made before the links changed may have
    been uploaded as build 1; `static-check.py` no longer names the number, only that both configurations agree.
  - `APP_STORE_METADATA.md` has the store's texts as given for the form: the promotional text, the description
    (analysis when asked, the export, Siri), the keywords without the words of the name, the notes for App Review
    (background processing, the export, the permissions), and the two declarations for China mainland.
- **Analysis when asked — a day's videos with one button — and the export for the Mac (2026-11-29, second round;
  branch `tv-remote`).** Asked for: "no automatic analysis for now; add a button that analyses all the videos of a
  given day", and "get ready to connect to the Mac version: choose and export several days of the training diary and
  the videos". Not built in Xcode and not run on a device.
  - **A video is analysed when the person asks.** Saving a video — recorded, imported, a test's, a recorded
    exercise's segment — no longer queues it. *Records* opens with a card, **Videos to analyse**: the days that have
    videos to analyse, newest first, each with **Analyse** (`Features/Album/AnalysisDaysCard.swift`). The button asks
    for every video of that day that lacks a pass, oldest first, as one batch (one progress, one notification), and
    tries again the ones that failed before. One video can be asked for from its own page (*Not analysed yet ·
    Analyse*) or from its test's result (*Analyse this video*). *Settings › Analysis › Analyse new videos
    automatically* (off) brings the earlier behaviour back.
  - **One gate.** `LocalStore.nextStep(for:)` — what every part of the queue asks before it does anything — now
    lets a pass that reads the video (the first pass, the full-rate pass, the hand points) run only when analysis is
    automatic or the person asked for that video (`Services/AnalysisRequests.swift`, Foundation only). What only
    rewrites stored data never waits. What was asked for is kept across launches: an analysis iOS stopped half-way
    carries on by itself; a finished or failed one is forgotten. Nothing else of the queue changed: pre-emption,
    checkpoints, pause, "only while charging", notifications. iOS is no longer asked for background time on account
    of videos nobody asked for. Turning the switch off stops at once what nobody asked for (it keeps what it has,
    with a checkpoint) and announces nothing.
  - **No screen promises an analysis that will not run by itself.** Ten places said "it is analysed after the
    session", "in the next minutes", "Save and analyse": each now has two wordings, chosen by the switch, in one file
    (`App/UX/AnalysisWords.swift`); two more sentences were reworded to be true either way. A test's result and a video's page
    say *Not analysed yet* where they used to wait for an estimate; the processing panel no longer says "All videos
    are analysed" while some wait to be asked for. The privacy policy says when a video is analysed.
  - **The export for the Mac** (*Settings › On this device*, and *Records › Trends*; `Features/Exchange/`). The
    person chooses days — each listed with what it holds; *Last 7 days*, *Last 30 days*, *Select all* — and what
    goes with them: the videos, the movement data already worked out, the tests and questionnaires, the profile.
    MoveYears makes **one folder**: the training diary of those days (the exercises marked as done, the plan's
    sessions stamped, the recorded sessions as stored, every video listed with its exercise, session and plan) and
    the files asked for. *Share the folder* (AirDrop to a Mac) or *Save to Files*. Nothing is chosen for the person,
    nothing is sent by the app, and its copy is removed when the page is left.
  - **A documented format, `moveyears.exchange/1`** (`EXCHANGE_FORMAT.md`; `MoveWell/Exchange/`, three Foundation-only
    files the Mac version can compile as they are). `manifest.json` lists every other file with its size and
    SHA-256 and is written last — a folder without it is not complete; dates are ISO 8601 in UTC to the
    millisecond, written with integer arithmetic so that every platform writes the same text; days are the person's
    calendar days, with the time zone recorded. Only the chosen days leave, and of them only what was asked for
    (without the results, neither the tests nor their videos); no checkpoint of a stopped pass is copied; the app's
    own files are only read; an export that is stopped or fails leaves nothing. **`Scripts/read-exchange.py`** reads
    and verifies a folder with none of the app's code: in the Linux run, the folder the Swift writer makes is whole
    for it, and 18 damaged copies are refused, each for its own reason.
  - **Not done.** No Mac app exists: nothing reads the folder back, and importing, merging and the way back to the
    iPhone are not designed (`EXCHANGE_FORMAT.md` §9). The folder is not encrypted and not zipped. No button for a
    day inside the album's own day headings (the card lists the days), no "analyse this day" by Siri, no analysis on
    a schedule. Whether AirDrop takes a folder of several gigabytes from the share sheet, and whether the copy
    inside the phone is a clone (no extra space), are to be seen on a device.
  - 63 new texts in three languages, 2 reworded (2,486). Linux: the whole run passes on the final code — unit 133 (60 before: +17 for the rule of asking, +56 for the
    folder, on real files), store 193 (149 before: +44, the real queue with stand-ins for the analysers), exercise 233,
    ux 131, interaction 60, recorder 105, exercise measures 92, check review 102, reliability 117, protocol 24, the
    two-pass pipeline; session simulation 98; the six type-checks against stand-ins without an error (the card and
    the export screen in `review-ui-typecheck.sh`); `swift test` 22. The Python reader finds the Swift-written folder
    whole.
    Deliberate breakages: 103, all caught in the end, not all at first. The rules (47: asking 12, the folder 35): 45 at
    first — one survivor was a condition that did nothing (`key.count == 10`, removed), the other showed that nothing
    checked *when* a stop is asked about (a check added: no video has been copied when it is). The static rules (50):
    44 of the first 47 — the three misses were holes in the rules themselves (the rule on the contract's keys read
    only the first structure inside the manifest and looked for a key anywhere in the document; the rule on stopping
    accepted a sentence the writer has twice), rewritten, with three more breakages. The queue itself (6, each a
    build of the store harness): 6. Before any of this, the unchanged checks did not compile in the breakage
    runner: one expectation took the type checker too long, and the same line then failed the unit build.
- **MoveYears · 常动: colour by function that holds for colour-blind eyes, tidier pages, Siri, the name (2026-11-29;
  branch `tv-remote`).** Asked for in one message: better looks, layout and colour; colour that tells the functions
  apart and is colour-blind friendly; a few Siri commands that open a given part by voice; and the product's name,
  *MoveYears · 常动 — Personal Movement Intelligence Platform*. Not built in Xcode and not run on a device.
  - **Three functions, three pigments** (`App/UX/UXTokens.swift`: `UXArea`). Exercise is vermilion (朱, `B5360E`;
    dark `EE6A3A`), Checks is indigo (靛, `3C3D86`; dark `8E8ADC`), Records is teal (青, `157171`; dark `3FA39B`), on
    the same warm paper. Each has its fill, its pressed fill, a soft fill and the text that goes on it, in light,
    dark and both Increase Contrast modes. A screen gets its function once, with `.uxArea(_:)` (an environment value
    and the tint); the shared controls read it — the filled button, the status badge, *Read more*, a folded group,
    the framing checklist — so the same button is vermilion in Exercise and indigo in Checks without being told. The
    tabs wear their pigment and the selected tab takes its own; a sheet takes the pigment of what it is about (the
    recorder, the processing panel and the movement trends are Records; *When to get help* and the report are Checks;
    the profile and Settings keep the tab they were opened from); Follow Along is vermilion wherever it is opened.
    Before, one sage green meant everything, blush meant "careful" and gold meant "notice".
  - **Colour is never the only sign.** Every function also has its symbol (`figure.flexibility`, `checklist`,
    `chart.xyaxis.line`) on its tab, its rows (`App/UX/SymbolChip.swift`: a symbol on the soft fill) and its welcome
    line, and its name. Caution is amber with its triangle, an alert carmine with its own symbol and words.
  - **Measured for colour-blind eyes, not judged by eye** (`Checks/contrast-check.py`, 423 measurements). The
    pigments and the far view's phase colours are simulated for protanopia, deuteranopia and tritanopia (Machado,
    Oliveira and Fernandes 2009, full severity) and their distance taken in OKLab (× 100): the three pigments stay at
    least 8.5 apart under every simulation in every mode (gate 8) and 15.8 with full colour vision (gate 15); the
    phases at least 8.6 under protanopia and deuteranopia. WCAG contrast as before: text 4.5:1, marks 3:1, now for each
    function's pairs. What the old colours did and these no longer do: the far view's "moving" green and "problem"
    red were 2.8 apart under deuteranopia (the same colour, in effect); gold text on paper was about 3.3:1; a white
    label on a dark-mode pigment about 3:1; the fall alarm's dark red was 11 from the usual near-black stage under
    protanopia (now carmine `C0264A`, 24). One collision cannot be removed by hue — to a protanope vermilion and
    amber are both a dark yellow — so the caution text is a dark olive (9.4 apart by lightness) and always has its
    symbol. `static-check.py` keeps the old palette, raw system colours (`.red` beside `.green`), pigment text on its
    own soft fill, white on a pigment and the system's prominent button on a pigment out of the sources.
  - **Pages.** Titles are the system's sans in bold instead of a serif (one family throughout; Dynamic Type as
    before). Cards are one thing — the row fill with a hairline (`uxRowCard`) — instead of several fills and
    shadows; rows start with a symbol chip, so a page is scanned by shape as well as by words; filled buttons have a
    14 pt radius and deepen when pressed. The welcome's first page says what the app is: the name, the tagline and
    the three parts with their colours, before the safety pages. *Settings › About* gives the name, the category and
    the tagline. The bundled 3D pages follow (the exercise library vermilion, the test guide indigo), as do the exported
    video's title card, the website's pages, the app icon (the same walker, on vermilion) and the accent colour.
  - **Siri** (`App/Voice/AppShortcuts.swift`, App Intents; `App/UX/VoiceCommand.swift`, the rules, Foundation only).
    Seven App Shortcuts, there as soon as the app is installed, with phrases in English, 简体中文 and Español
    (`AppShortcuts.xcstrings`): today's exercise; the exercise library; a test (Timed Up and Go, five chair stands,
    30-second chair stand, standing balance, 4-metre walk — "Which test?" when none is named); a guided check (falls
    risk, strength and mobility, muscle health); my trends; the report for the doctor; when to get help. For
    example "Start my exercise in MoveYears", "用常动做计时起立行走测试", "Revisar mi riesgo de caídas con MoveYears".
    *Settings › Siri*
    shows the phrases (the system's own tip views) and a link to the Shortcuts app.
    **A command opens a page and starts nothing**: today's exercise opens Follow Along's setup, where nothing moves
    until the person says they are ready; a test opens at its five safety questions, as the day's next trial; a
    guided check at its first step. **A command never interrupts**: while a test, a session, the recorder or any
    sheet is up it is refused and Siri says why; so too before the welcome and the first profile are done and while
    the album cannot be opened. Without a profile, a test, a check, the trends and the report land on their tab,
    which asks for one. An accepted request is carried out once by the screen that owns the page and dropped if
    nobody took it within 20 s — a page never opens by itself later. The intents only hand a command to these rules;
    they open nothing and write nothing themselves. Siri also answers to "Move Years" and "Changdong".
  - **The name.** Everything a person reads says **MoveYears** (简体中文: **常动**; in full *MoveYears · 常动*): the
    home screen, the permission prompts, 46 texts, the welcome, Settings, exported files and their watermark, the
    doctor's report and its FHIR device name, the website, the privacy policy (now with a section on Siri) and the
    App Store texts (*MoveYears: Movement & Mobility* / *常动：运动与身体能力*; "Understand how you move. Keep doing
    what you love."). The texts no longer present it as an app for older adults only. **Not renamed**: the bundle ID
    `com.ziqingshi.movewell`, the Xcode project, target, module and folders, the type names, the data folder, the
    stored formats and the repository — renaming those changes nothing a person sees and risks the data and the
    build; `Brand.swift` holds the names in one place.
  - 35 new texts in three languages, 46 renamed, 3 removed (2,423); 7 App Shortcuts with 17 phrases per language.
    The screenTap protocol is 0.1.1 (its instruction names the app). Linux: unit 60, exercise 233, ux 131 (90: +41 for the
    voice rules), interaction 60, recorder 105, measures 92, check review 102, reliability 117, protocol 24, store
    149, pipeline, session simulation 98, the five UI checks, and `voice-typecheck.sh` (new:
    the intents, their shortcuts and the Siri page against a stand-in for App Intents written from Apple's
    documentation); the screens that cannot be opened as files (`RootView`, `ChecksHomeView`, `ProgressTab`) are
    type-checked through copies of their changed lines, which `static-check.py` now keeps in step with the screens.
    `swift test` 22 — after one of them, which took "0.1.1" for "some other version", failed on the protocol's new
    number and was made independent of it (`Checks/linux/swift-test.sh`, new, runs them in the check copy). Every
    Swift file parses. Deliberate breakages: 29 of 29 in the static rules (9 colour, 3 name, 15 Siri, 2 copies out of
    step); 11 of 11 in the colour measurements, 5 of 5 in the localisation rules, 18 of 18 in the voice rules'
    behaviour. Two breakages were first missed and each showed a hole that is now closed: the fall alarm's fill had no
    measurement at all, and "a request is kept for hours" passed because the check compared the 20 s with itself.
  - **Not done, and to decide.** The name now speaks to every adult; the content does not yet: the checks and their
    cut-offs are the older-adult standards, and the library is fifty neck, upper-body and trunk movements. No widget,
    Live Activity or Watch app; no exercise or plan named by voice; no dark or tinted icon. No screenshot of the app
    exists — the preview delivered with this round is drawn from the tokens. The bundle ID, the repository and the
    support pages are still `movewell`. Device checks: `UX_VALIDATION.md` §3, last block.
- **The album by plan in three levels; curves for the hand and foot movements (2026-11-28, third round; branch
  `tv-remote`).** Two of the gaps listed in answer to "what was not done?", picked by the person who asked. Not built
  in Xcode and not run on a device.
  - **Recordings › By training plan is now plan → exercise → days or months** (`Features/Album/RecordingGroups.swift`,
    `ArrangedRecordings.swift`), the order that was asked for. Under each plan, and under *outside a plan*, the
    videos are divided by exercise and each exercise by day or month. An exercise is one row with its name and how
    many videos it holds, opening in place (a native disclosure). A plan's only exercise is open; with several, each
    is closed until opened, so a plan first shows which exercises it has. A group is divided only when every one of
    its videos names an exercise — otherwise it stays as it was, so that no video goes out of sight. *By date* and
    *By exercise* are unchanged, as are selecting and deleting. What was opened is kept while the screen is open,
    not after.
  - **The hand-movement and foot-movement tests have curves under their videos** (`Assessment/NeuroTracks.swift`,
    `Features/CheckReview/CheckMovementPanel.swift`, `CheckReviewScreens.swift`), one for each part the app timed:
    finger tapping — thumb tip to index fingertip; opening and closing — wrist to fingertips (both in % of the palm's
    length); turning the hand — the turn in degrees around its middle position; toe tapping — the toes above the heel
    (cm; from a 3D track only, like its number); leg lifts — the foot above where it rests (cm, or % of the shin's
    length from a 2D track). **The curve is the signal the count read, and each dot is one movement counted.** The
    count now hands back what it was counted on (`NeuroMeasures.cycleTrace`; `cycles` is its numbers), so the dots
    are the number in the result by construction rather than a second detection that could disagree with it. Under
    each curve: how much of the part the camera saw. A part's title plays that part, and the cursor follows the
    video, as for the arm test. Dots shrink when there are many (fast tapping) so that each can be told from the
    next. A part seen too little to count still shows what was seen, without dots; a hand or foot that never
    appeared has no curve.
  - **The numbers have not changed**: the parity tests against the Python reference pass on the refactored count
    (`swift test`, the 52 fixtures), and the measures read the same signal and floor as before (`handSignal`,
    `handFloor`, `footSignal`, now shared with the curve).
  - **Still without a curve**: the tremor recording and the walking tests (heel-to-toe; toes and heels). **Still not
    there**: a quality grade (no validated basis: the measures are described, not graded), the review's extra
    measures in the doctor's report, feedback on the movement while it is being done.
  - 7 new texts in three languages (2,391). Linux: check review 102 (72: +10 for the album's levels, +20 for the
    curves on a synthetic hand and leg); the rest as before (unit 60, exercise 233, ux 90, interaction 60, recorder
    105, measures 92, reliability 117, protocol 24, store 149, pipeline, session simulation 98, the five UI checks);
    `CheckReviewScreens.swift` (Xcode only) parses. Static rules extended: 25 of 25 deliberate breakages caught; 4 of
    4 breakages of behaviour (a video without an exercise hidden, a dot dropped, the other hand read, the foot's zero
    lost) stop the check-review harness at the check that names them.
- **Simpler pages: three tabs, today's one thing to start, folded choices, the guided checks first (2026-11-28,
  second round; branch `tv-remote`).** Asked for after the previous round: "the pages can be adjusted and simplified
  further; look at fitness apps." Not built in Xcode and not run on a device.
  - **What was counted first.** The Exercise tab had seven blocks on one scroll, two prominent buttons at its top and
    five ways to start; Follow Along's setup had up to six controls, four lines and two paragraphs above *I'm ready*,
    which was off the screen; from opening the app to the figure moving took four taps and a scroll; the Checks home
    had up to 32 entry points; trends were reached from three tabs. Fitness apps for the same people open on today's
    one session (Bold's *Today's Plan*, Hinge Health's daily playlist), keep three or four tabs, remember the choices,
    and the review of usability tests with older adults (Gomez-Hernandez 2023) asks for fewer paths to a task, the
    secondary functions hidden and fewer elements on a screen, "even if it means fewer features". The two directions
    were chosen by the person who asked: three tabs opening on today, and the guided checks first.
  - **Three tabs: Exercise, Checks, Records** (`App/UX/RootTabs.swift`). Records is Recordings and Progress in one
    (`Features/Dashboard/RecordsTab.swift`): a switch at its top between the videos and the trends, the half last
    shown kept. The first launch lands on Exercise; a tab kept by an earlier version opens Records (for Recordings and
    Progress) or Exercise (anything unknown).
  - **The Exercise tab opens on today** (`Features/Exercise/ExerciseToday.swift`): one card with one button, chosen
    from what is on this iPhone — the pinned routine, else the weekly plan in use (its next session, with how many
    exercises and about how long; or its stamped week), else the routine last followed, else *Choose a plan* — then
    this week's stamps and two rows that lead one level down: *Exercise library* (the search, seated or standing, the
    body area, My exercises, every exercise) and *My plans and routines*. A back button at the top left returns to
    today. Pinning a routine and using a plan both ask for the top: the later choice has it (*Use this plan* unpins).
    The plan card lost its second button while a session is waiting; *Explore exercises* is gone (the library row
    says what it is).
  - **Follow Along's setup**: the name and the length; what to have ready and when to stop (never folded); one row,
    *Options*, that says what is chosen (*Pace: normal · Spoken cues · Coaching · Keeps going · Show me*) and opens
    the same choices as before, kept from last time; a session's exercises folded the same way; *I'm ready* fixed at
    the bottom. Turning on *Film me while I follow* puts where the phone goes and what is kept in the open at once.
  - **After a session**: the exercise-by-exercise switches are folded into one line (*Counted as done: 5 of 6
    exercises*) with *Change what I did* — open by themselves when nothing is turned on; after the stamp, one large
    *Done*.
  - **The Checks home** leads with the three guided checks, each saying how far it is, then the report and when to
    get help; the video tests, the questions and measurements and the neurological movements are each one row that
    opens in place (`App/UX/FoldedGroup.swift`, a native disclosure) and stays open once opened; *On your own, on the
    TV* is one row. No test, question or measurement was removed or reordered inside its group.
  - **Not changed**: the tests, the analysis, the results, the session itself (every exercise still starts on the
    person's Begin; with *Keep going by itself* only the first), Settings, the session screen's top bar. From opening
    the app to the figure moving: three taps, no scroll (was four and a scroll).
  - 30 new texts in three languages, 14 removed (2,384). Linux: exercise 233 (221), ux 90 (80), the rest unchanged;
    UI checks: exercise 21 files, recorded 41, the onboarding check now also compiles the Records tab; the four
    screens only Xcode compiles (`RootView`, `ChecksHomeView`, `ProgressTab`, three one-line text changes) parse;
    static rules extended: 25 of 25 deliberate breakages caught, after one rule that had let its breakage through
    (a search field on today) was tightened.
- **The neurological tests report what they measured; the upper body alone; an exercise video's review; the album
  by plan and exercise; the coach (2026-11-28; branch `tv-remote`).** Asked for after trying the previous round on a
  device. Not built in Xcode and not run on a device.
  - **Why a neurological test showed no result after its analysis.** The numbers were computed and stored, but shown
    only at the bottom of the result page: these tests have no standard value, so the tile, the history and the card on
    the video said just *Recorded* or *Result*. Now the headline says what the video counted (*≈ Right 8 touches · left
    7 touches*), still marked as a video estimate, and under the test's video there is a card
    (`Features/CheckReview`): the video's time labelled with what the app said and timed (each instruction, each part
    from its start cue to its end; a tap plays it), the numbers with the right and the left side next to each other,
    and — for the arm test — each part's curves: the fingertip's distance from the nose with every touch marked, the
    elbow's angle, the wrists' height while the arms are held out. *Movement record* (from Progress and from the
    neurological section of Checks) lists every recording of a test by date with those numbers, and draws a measure
    over the dates once it has two days.
  - **"Quality", described and not graded.** The rows that say how the movement went — how close to the nose, the
    wobble there, the rhythm's variation, the elbow's range, how much the camera saw — have their own heading. No
    score, no "normal", no better or worse: these tests are recorded for the doctor (§2.3), and a grade needs a
    validation against clinical ratings first.
  - **The elbow.** In finger-to-nose the elbow bends and straightens about once a second; the kinematic panel
    averaged every curve over about a second, which levelled exactly that. Joint angles now keep their bins with at
    most 0.3 s more. The test's result also gives the elbow's range (most bent to straightest, 2nd to 98th
    percentile, from a 3D track only), with the rhythm's variation and the share seen (`Assessment/NeuroTracks.swift`,
    Swift only; made again in the background for earlier recordings; not yet in the report or the exports).
  - **Sound.** The tests' videos have no sound track (the camera's audio connection is off). So a "stimulus" is not
    found in a recording: the app keeps the moment it began each instruction, gave the start cue and ended the part,
    as times in the video (`TestConditions.cues`; recordings made before this keep only each part's start and length).
  - **Legs that were not filmed are not reported.** With the phone on a table only the upper body is in the picture,
    but the 3D model always returns a whole body and guesses the legs. Whether the legs were in the picture now goes
    by YOLO's own keypoints (a knee and the ankle below it in a quarter of the person's frames;
    `Motor/BodyCoverage.swift`). If not: no leg speed, activity, knee or hip angle, lift, balance or four-limb pattern
    in the review (digest version 4), and the 3D figure is drawn seated — thighs forward, shanks down, feet flat,
    placed once from the person's own trunk and leg lengths — with a line saying its legs are not the person's and
    not measured (`InstantHMR/HMRSeated.swift`; for drawing only).
  - **A recorded exercise's video** shows its labelled time and its own measures only; the Kinematics, 3D, Summary
    and Noticed panels are no longer under it.
  - **Recordings by training plan or by exercise**, each then by day or by month (*Arrange recordings* on the
    Recordings tab; `Features/Album`). A recorded session of a weekly plan now keeps the plan with each video.
    Exercises recorded outside a plan, the checks' videos and other videos follow; nothing is dropped. Videos recorded
    before this round carry no plan.
  - **The coach** (`Features/Exercise/ExerciseCoach.swift`; *Coaching* in the Follow Along setup, on by default).
    When an exercise is introduced, how it goes in one sentence; while it runs, three reminders — the movement's main
    point, one that belongs to its kind, and to stay within comfort — each near the start of a demonstration, never in
    the first or the last, and at least nine seconds after whatever was said before. Words for all 50 exercises (36
    movements; seated and standing forms share them), in three languages, in the manner of the NHS sitting exercises
    and with a picture for the movement where one helps. **Written for MoveWell and not reviewed by a physiotherapist;
    the same for everyone, and not based on the camera: the app does not watch or correct the movement.** It never
    praises, blames, counts the person's repetitions or tells them to push.
  - 156 new texts in three languages, 1 removed. Linux: unit 60, exercise 221 (190), ux 80, interaction 60, recorder
    105, exercise measures 92, check review 72 (new), reliability 117, protocol 24, store 149, session
    simulation 98 (96); UI checks: recorded 40 files, exercise 20, review 3 (new); static rules extended: 30 of 30
    deliberate breakages caught.
- **The start count, several exercises in a row, weekly plans, labelled videos with their own measures, trends by
  day, the language button (2026-11-27, second round; branch `tv-remote`).** Asked for after trying the recorded
  exercise on a device. Not built in Xcode and not run on a device.
  - **Why there was a wait between *I'm ready* and the start.** Three things happened one after the other: the session
    waited to *see* the hand lowered (at a table a lowered hand leaves the picture, so it waited for a timeout), then
    for the camera to start its file, then a fixed pause — with only *Starting* on the screen. Now they run together:
    the file is asked for the moment the choice is made, the screen counts 3 · 2 · 1 (0.7 s each) under the exercise's
    name, the voice says *Lower your hand. It starts after the countdown*, and the figure moves when the count is over
    and the camera has confirmed the file — a slow camera holds the count on 1. The start no longer waits to see the
    hand come down (a hand cannot choose during an exercise anyway), and with upper-body framing a hand out of the
    picture counts as lowered after half a second for the next choice. The count is part of the video; a video in
    which no exercise began (ended or paused during the count) is removed, not saved.
  - **Several exercises in a row** (*Keep going by itself* in the setup; on by default when there is more than one
    exercise, remembered). The first exercise still waits for the person (in a recorded session: *I'm in place*, then a
    count of five). After that each rest — at least five seconds — counts down to the next exercise, named on the
    screen, and it begins by itself; *Get ready* is said three seconds before; the rest offers *Start now* and *+30 s
    rest*; Skip goes to a rest, not straight into the next exercise; a pause never ends by itself. In a recorded
    session the next video starts about 2.5 s before the rest ends, the rest waits if the camera has not confirmed it,
    and nobody in the picture for five seconds of a rest pauses the session. Off, or with one exercise: as before.
  - **Weekly plans** (`Features/Exercise/ExercisePlans.swift`, `PlanViews.swift`). A card at the top of the Exercise
    tab: this week's sessions and the next one, one tap from Follow Along's setup. Four sample plans (seated neck and
    shoulders, seated arms and trunk, standing shoulders and posture: three sessions of six exercises each; five short
    seated sessions) — put together from the library by body area, the same for everyone, and said to be: not chosen
    for the person, not a prescription — and plans of one's own (up to seven sessions). The order is a suggestion; a
    session counts for its week only when the person stamps the day in the summary; weeks start on Monday; no streak,
    goal, target or "behind". IDs only, with the app's settings (`exercise.plans`).
  - **A recorded video says which part is what, and is measured as its exercise** (`MoveWell/ExerciseAnalysis`,
    `Features/ExerciseReview`). Each movement window now records how its demonstrations ran, so the review labels the
    video's time (*Get ready*, each demonstration, the end) and plays a part on a tap. After the 3D analysis the
    exercise's own movement is measured — the head's turn, nod, tilt or glide; the arms' raise or reach back; the
    elbows' bend; the shoulders' turn or lift; the trunk's lean, side bend or twist; one to three measures for each of
    the 50 exercises — from the video's own start position and in the trunk's own frame (a leaning phone or a turned
    chair does not change them): the largest to each side and each demonstration's values, with the curve over time.
    A movement inside the tracking's jitter is *too small to tell*, not a number. On synthetic figures: within 1–2°
    clean, and a 60° head turn within 3.4° with 6 mm of keypoint noise. **Experimental video estimates, not checked
    against a clinical measurement:** no norm, no score, not in the report for the doctor.
  - **Trends by day**, after MoveGrow's movement panel: *Movement trends* (from the Exercise tab when the recorded
    exercise is on, and from Progress) — choose the exercise and the measure, see each day's value (the day's largest;
    left and right as two lines) or each video's, tap a point to read it and open that day's video. The line under the
    chart gives the difference between the first and the latest day and does not call it better or worse. Videos
    analysed before this round are measured in the background.
  - **The language one tap away:** the globe at the top of every tab (中 / EN / ES); Settings › Language stays.
  - **Found by running the session, and fixed.** A new check runs the app's own session, engine, recorder and hand
    control in real time on Linux against a simulated camera and a person made of keypoints
    (`Checks/linux/session-sim.sh`, 96 checks in eight runs, 9 of 9 deliberate breakages caught). It found: the next
    file of a block that outlasts the longest file (10 minutes) was refused, because the camera is not free inside its
    own *finished* callback — in the tree since the TV round; a file that failed to start left the screen on
    *Starting* without end — also since the TV round; and one line of this round's initialiser used a property before
    all were set, which Xcode would have refused to compile. The four UI checks now run the compiler as far as SIL, so
    that last kind is reported on Linux too.
  - 137 new texts in three languages, 7 no longer used removed. Linux: unit 60, exercise 190 (124), ux 80 (73),
    interaction 60 (46), recorder 105 (84), exercise measures 92 (new), reliability 117, protocol 24, store 149,
    session simulation 96 (new); UI checks: recorded 39 files, exercise 19; static rules updated for the continuous
    exception and extended (plans, measures, the count, the pre-roll, the camera's order, the privacy texts): 34 of 34
    deliberate breakages caught, after one rule that had let its breakage through was tightened.
- **The person live beside the figure (2026-11-27; branch `tv-remote`).** Follow Along showed only the demonstration
  figure once it started, and the recorded exercise showed the camera only while getting into place. Not run on a
  device yet.
  - **Follow Along: "Show me beside the figure", on by default** (`Features/ExerciseMirror`). While the session is on
    the phone's own screen, the front camera shows the person as in a mirror beside the figure, with their skeleton
    from the live pose (YOLO26n-Pose on the device): side by side in two tall panes on a phone in portrait, three
    columns (figure, person, words) on a wide screen. Nothing is recorded, stored, compared or scored, and nothing
    leaves the phone; filming a session remains the separate recorded exercise. Off while the phone is the TV's remote
    (it is in the hand then) and at the summary; a button on the session's screen and a switch in the setup turn it
    off, remembered. Without camera permission the pane says how to allow it and Follow Along goes on; with nobody in
    view it says how to stand the phone.
  - **Recorded exercise: the person live during the exercise too**, beside the figure on the TV and on the phone on its
    stand (the camera films anyway), with "You" on the pane.
  - The camera permission text, the privacy policy (app and web), the Exercise tab's note, the spec and the README say
    so; static rules: the live picture records, stores and analyses nothing, only on the phone's own screen during the
    session (2 of 2 mutations caught). 8 new texts in three languages, 1 no longer used removed (2,083). Type-checks:
    exercise 17, recorded 30 (with `Features/ExerciseMirror`).
- **Upper-body exercises at a table, quieter corrections, bigger buttons, no stretched figure (2026-11-27; branch
  `tv-remote`).** Found when the app was first built in Xcode and tried; none of the changes below has run on a device
  yet.
  - **Upper-body exercises need only the upper body** (`ExerciseFraming` in `ExerciseLibrary.swift`; the setup check's
    new `SetupNeed.upperBody`). The 21 seated neck and upper-body exercises need the head, the shoulders and room for the
    hands — the person may sit at a table, the hips, legs and feet may be hidden, and the phone may lean. A recorded
    session uses it when every exercise in it is such an exercise; standing and trunk exercises keep the whole body.
    For the upper body the check no longer asks for the feet ("tilt it down a little"), never mentions a tilted or
    leaning phone, measures the person from the shoulders when the hips are hidden (it used to say "Step into view" at a
    table), wants about a metre (closer than the 2 m for the whole body), and asks to raise the phone only when the head
    is cut off. The setup screen, the far view's line, the spoken "Good" and the Follow Along setup sheet say what has
    to be in the picture. The setup advice now lives in `Live/SetupAdvisor.swift` (Foundation only), checked on Linux.
  - **Corrections said, not nagged** (`SetupAdviceSpeech`): in the recorded exercise and the tests on your own, the same
    correction is said at most three times (per station), and one that is only worth fixing (a slight tilt, off to the
    side, a bit far) once; the screen keeps showing it.
  - **Buttons sized from the screen** (`ExerciseActionButtons` as a control deck): the primary action full width and
    about a tenth of the screen's height (68–104 pt on a phone in the hand, 84–132 pt on the phone used as a remote), the
    others side by side beneath it at three quarters of that, each with its symbol above its word; hand choices keep
    their left-to-right order; one under the other at the largest text sizes. The hand-choice pads on the phone on its
    stand take two fifths of the width and a fifth of the height each (a quarter of a TV's width). The figure gives up
    a little height (46 % → 40 %). A row of progress pips (done, this one, to come) under the top bar.
  - **No stretched figure after the TV** (`exercise-library.html`, `ExerciseViewerSlot`): when the shared web view moved
    from the TV back to the phone, the page could keep its canvas at the TV's shape and the phone showed the figure
    squashed. Every drawn frame now checks the canvas against its box, the page measures again on the app's
    `relayout()` and on window resizes, and the slot asks for it whenever its size changes.
  - Checks: unit 60 (+13: the setup advice for the whole body, the upper body at a table, tilt and lean, head cut, far,
    close, distances), exercise 124 (+3: framing), ux 73 (+2), recorder 84 (+7: the spoken corrections), the page's
    canvas after a move between screens in headless Chrome; static rules (4 of 4 mutations caught); 8 new texts in
    three languages (2,076).
- **The widest lens, the front camera without a TV, and the exercise records as a stamp card (2026-11-27; branch
  `tv-remote`).** None of it has run on a device yet.
  - **Each camera takes its widest picture** (`Models/CaptureLens.swift`, `CameraController.useWidestCamera`). Of the
    phone's physical cameras on the side asked for (ultra-wide and wide; no virtual multi-camera, which switches lenses
    by itself), the 1280 × 720 format with the largest field of view that reaches the frame rate asked for — on most
    iPhones the back camera's ultra-wide (0.5×) lens, about 100° across instead of about 65°, so the whole body fits from
    closer. The picture's size stays 1280 × 720 (files, analysis and storage estimates unchanged); geometric distortion
    correction on, no digital zoom. With no such format, the wide lens and the session preset, as before.
  - **The front camera when the person films themselves and no TV is connected** (the recorded exercise, the tests on
    your own), so the phone's screen — the picture, the big words, the hand choices — faces them; with a TV, or a helper
    at the phone (the tests, Record), the back camera. Chosen once when the session starts and never changed while it
    runs. The front camera's files and pose frames are not mirrored (left stays the person's left, as with the back
    camera); only the screen shows the picture as a mirror. Center Stage is turned off (it crops and pans by itself). In
    portrait the front camera takes the upright angle its own sensor needs from the rotation coordinator (90° or
    270°). The setup sheets say which side films and how to stand the phone; "The phone is lying down" names the screen
    or the back camera.
  - **The lens is kept with each recording** (`Memory.lens`, `RecordingSegmentRecord.lens`, optional, so older albums
    and records read unchanged). The 3D analysis still uses InstantHMR's default focal length; a later analysis can use
    the real one.
  - **The records as a stamp card** (`Features/Exercise/ExerciseStamps.swift`, `ExerciseRecordsViews.swift`; laid out
    like a game console's results screen). The summary after Follow Along or the recorded exercise: the day's stamp
    waiting at the top, three big tiles on solid colours (how long the demonstrations played, how many played to their
    end, days stamped this week), every exercise as a big row to tick, and one button — *Stamp today*. The person's own
    stamp then lands on the day (a short spring; none with Reduce Motion) and the week's stamps show below. The
    recorded exercise's saved-videos note is a card in the same screen. The Exercise tab's *This week* shows stamps with
    the day's number and opens the **stamp card**: the month, a stamp on each day with marks, the chosen day's exercises,
    up to the 60 days the marks are kept. On the TV the session ends on a **results board** (the headline and two big
    tiles; never the routine's title) asking to tick and stamp on the phone. As before: only the person says what they
    did, the tiles show only what played (never a count of movements), no streaks, no goals, nothing lost by a day off.
    Same storage (`exercise.done`), nothing new kept.
  - Checks: ux 71 (+13: the lens choice, the side, the record), exercise 121 (+11: the results, the stamp month), static
    rules for the side, the lens, mirroring, Center Stage, the stamp card and the TV board (6 of 6 mutations caught),
    contrast 166 pairs (+36: the stamp's ink, the rows, the tiles), type-checks with new stand-ins (toggle and label
    styles, lazy grids, sensory feedback); 29 new texts in three languages, 2 no longer used removed (2,068).
- **The far view and the camera's own picture (2026-11-27; modelled on Bopstep v2.3's practice screen; branch
  `tv-remote`).** The live picture lagged and the words could not be read from where the person stands. None of it has
  run on a device yet.
  - **The picture is the camera's own frames** (`Live/LiveCameraView.swift`, `CameraController.addFeed`). It was a
    360-pixel picture made by the pose pipeline after each pose — about 7 a second, each already late by the pose
    model's time and a trip through the main thread. Now every frame the camera delivers goes, on the camera's queue and
    before the pose model sees it, to an `AVSampleBufferDisplayLayer` (shown at once; a frame the layer cannot take is
    dropped on screen only). The pose model runs on its own queue, one frame at a time, so neither the picture nor the
    camera's queue waits for it; it analyses as many frames as before (frames that came while it was busy were dropped
    by the camera before too). The view turns the frames upright and mirrors them on screen only; the skeleton is drawn
    over it at the pose rate, and the wrists glow while the hand control sees a raised hand. The pose pipeline makes no
    picture unless a screen asks (`wantsPicture`, now off). Shown, as before, only while getting into place. AirPlay
    still adds its own delay (often a few tenths of a second); a USB-C or Lightning to HDMI cable adds almost none.
  - **Readable from a few metres** (`ExerciseStageViews.swift`: `ExercisePhaseBand`, `ExerciseFarWords`,
    `ExerciseFarRestClock`; phase colours `uxPhase*` in `UXTokens.swift`, measured on the TV). The recorded exercise's
    setup fills the screen with the camera picture, darkened at the top and bottom, one large correction banner (52 pt
    on the TV, 34 pt on a stand) and the two hand choices as large pads at the left and right edges, with the dwell ring
    on the pad. While moving, the TV and the stand show a coloured band with the phase in one or two words (*Get
    ready*, *Follow along*, *Rest*, *Paused*…), the exercise's name in 60 pt, the demonstration as a large *2 / 3*, one
    short line, and the rest's countdown in 150 pt. Follow Along on the TV uses the same words. The unattended mode's
    setup shows the picture with one large banner over it (44 pt on the TV) instead of the list below it.
  - **The correction is also said** (once the person is a few metres away they hear it): in the recorded exercise
    through Follow Along's one voice (VoiceOver instead when it runs), a new correction after at least 4 s, the same
    one again after 12 s, and *Good: the whole body is in the picture* once, followed by how to choose *I'm in place*;
    in the unattended mode's placing, at most every 5 s, the same one again after 15 s, never over another voice. The
    projection carries the correction only in the setup stage (`ExerciseSetupAdvice`).
  - Checks: ux 58 (was 52), recorder 77, `recorded-ui-typecheck.sh` now also type-checks `LiveCameraView.swift` (25
    files; Core Animation and `AVSampleBufferDisplayLayer` stand-ins), contrast 130 pairs (was 114), static rules for
    the order of the picture and the pose model, the pose queue, no picture from pose frames, the advice's stage and
    its spoken rate (mutation of the order caught); 11 new texts in three languages (2,041).
- **UX engineering roadmap (2026-11-27; *Three High-Impact UX Engineering Projects*, PR 0–7; branch `tv-remote`).**
  Easier to read, continuous to move through, one exercise screen everywhere. None of it has run on a device yet;
  baseline, signposts and the device plan in `UX_VALIDATION.md`, rows in `IMPLEMENTATION_CHECKLIST.md`.
  - **Readable colours, measured** (`App/UX/UXTokens.swift`, `Checks/contrast-check.py`). Semantic roles — text on the
    page, supporting text, accent text, caution, on soft sage, on a filled button — each with an Increase Contrast
    variant; 114 real colour pairs measured in light and dark mode, pressed and disabled, and on the TV. Found and
    fixed: the system's prominent buttons draw white labels on any tint (3.4:1 on dark-mode sage, about 1.2:1 on
    dark-mode ink — the tests' *Done* and *Stop*): 50 buttons use `.uxFilled`; sage text on soft sage (3.46:1 in dark
    mode) in five chips; the gold "experimental" text (3.3:1) is now a status badge.
  - **Shared parts** (`App/UX`): the primary action button, a summary row and a status badge (words and a symbol,
    never colour alone), *Read more* (a native disclosure, never for consent or safety), a layout that stacks instead of
    shrinking at large text, and reading profiles for the phone in the hand, on a stand and the TV.
  - **Exercise opens on one action** chosen from what is on the iPhone (`ExerciseLandingAction.swift`): the routine the
    person pinned (*Show first on the Exercise screen*), else the routine last followed, else *Explore exercises*; a
    deleted or empty pinned routine says so instead of a dead button; nothing while searching or filtering. It opens the
    usual setup; nothing starts by itself and the camera never does.
  - **Checks are grouped by purpose**: what needs attention first (the status card, *Timing needs review*), then
    *Record a test*, *Review your results*, *Other ways to check*. **A result says beside its number** when it does not
    count (interrupted or stopped), when its timing needs review, when it is a video estimate and when the arms were
    used (`CheckResultStatus.swift`, the result gate's own rule); the number follows the text size.
  - **One sheet at a time, no guessed delay** (`App/UX/PresentationCoordinator.swift`). The root's five sheets are one;
    a second tap is refused, not queued; the tips → Photos chain waits for the tips' real dismissal. After Photos the
    import starts and the pill shows it — the processing panel opens on a tap (the 700 ms sleep is gone); an import
    with a problem keeps the pill, with its reason, until the panel is opened.
  - **Nothing lost to a redraw**: the Exercise tab's search, filters, selection, library, marks and routines, and the
    Follow Along cover with its session, live above the language boundary (`ExerciseWorkspaceState.swift`); a language
    change, or a tab switch, keeps them, and can no longer end a session that is running.
  - **One exercise screen** (`ExerciseStagePresentation.swift`, `ExerciseStageMapper.swift`, `ExerciseStageViews.swift`).
    The phone, the remote, the TV and the recorded exercise draw the same projection of the sessions' own state; the
    actions are descriptors carrying the state and a new state revision (a press from an earlier visit to the same state
    does nothing; Pause and End always work) or the choice and its revision. The projection is published only when it
    changes, so the screens no longer redraw with the 250 ms ticker or with every camera frame; the countdown, the
    figure, the camera picture and the dwell ring have their own small views.
  - **The figure is shown when it is drawn**: the page answers which exercise it drew after its next frame, for the
    latest request only; until then a plain placeholder with the exercise's name covers the previous exercise; if the
    page cannot load, *Try again*, and a moving session pauses.
  - **Recorded exercise**: the hand control's state in words for every phase; an optional practice the first time (one
    side, lower the hand, the other side, or skip), the hand and hold time in Settings; a camera that stops sending
    frames pauses a moving exercise after 3 s and says why (never resumes by itself; not a fall alarm); one setup
    correction at a time that holds still; REC only from the camera's confirmed start, and saving / saved / not saved
    from the files, in the session and in the summary. The summary now appears when the camera is off (the run view did
    not observe the session it held).
  - Checks: exercise 107 (was 91), ux 52 (new), recorder 77 (was 53), reliability 117 (was 113), the page's readiness in
    Chrome, `contrast-check.py` (new), static rules for every invariant above (9 of 9 mutations caught); 48 new texts in
    three languages, 6 no longer used removed (2,030).
- **TV, remote and recorded exercise (2026-11-27; *TV, Casting and Remote Interaction* plan phases A–B and the
  *Pose Control and 3D Exercise* plan's cores; branch `tv-remote`).** None of it has run on a device yet.
  - **The TV mirrors the phone except where MoveWell has a TV screen** (`Live/TVDisplay.swift`). The app's root
    registered the TV screen, so with a TV connected (and *Own screen on the TV* on) every part of the app showed a
    still "Tests on the TV" page there and never the phone's camera picture or exercise figure. Now only the TV-aware
    screens offer it — the unattended mode (its setup and its session) and Follow Along — through
    `.tvAccessory(_:)`; elsewhere the TV is a copy of the phone. Built with the iOS 27 SDK and on iOS 27 these are
    scene accessories and the app delegate has no role logic (Apple's guidance); on iOS 26 and earlier the scene the
    system offers gets MoveWell's window only while a TV-aware screen is up (`TVDisplay.wanted`) and none otherwise,
    which is a copy of the phone. Debug builds print the path and the content in a corner of the TV. *Use this
    phone's screen* / *Show on the TV* in Follow Along; the choice lasts while its screens are open.
  - **Follow Along on the TV, the phone as the remote** (`Features/Exercise/FollowAlongTV.swift`). The TV shows the
    figure large (the app's one web view, moved to the TV), the exercise and its place in the session, the
    demonstration under way or the rest's countdown, and the last cue; never the routine's own title. The phone
    shows big state-aware buttons (Begin, Pause, Resume, Skip, Next, +30 s), pace, spoken cues, *Use this phone's
    screen* and End. One clock, one voice, one renderer: the TV reads the same session. Every button carries the state
    it was shown for (`FollowAlongEngine.perform(_:shown:)`): a double tap never skips two exercises, a Next that
    arrives after the rest ended never starts the next one; Pause and End always work.
  - **Choosing with the body** (`Interaction/PoseInteraction.swift`, Foundation only): two-zone selection on the
    person's own body (raise a hand to the chest, move it towards a choice, hold 1.2 s, lower it), with navigation
    windows (closed while an exercise plays), the dwell on the frames' acquisition times only (late, repeated and
    lost frames and gaps add nothing), one command per hold, freezing when the person is not certain, the window's
    epoch and the screen's revision on every command, and a gate on the session's side (`InteractionGate`).
  - **The recorded exercise's parts**: the recorder (`Features/RecordedExercise/ExerciseRecorder.swift`, Foundation
    only: the cue only after the camera confirmed recording, a stop before that remembered, late callbacks of earlier
    files ignored, a start that never comes given up after 3 s, files split at their longest length, validated and
    committed once); records apart from the album (`Models/ExerciseRecord.swift`, `Services/ExerciseSessionStore.swift`:
    session → attempts → segments → movement windows, bounded event list, `exercise-session-<id>.json`); videos
    named `exercise-<segment>.mov` so that one found after a crash is registered under its own ID with its link;
    `LocalStore.registerRecording` (a caller-given ID, idempotent); `Memory.exercise` and `Memory.analysisPin`: a
    recorded exercise's analysis is pinned to InstantHMR at saving — the queue uses it whatever Settings choose, holds
    it with a reason when the model cannot run (and never keeps another engine's result as it), and never re-analyses
    it for an engine change. The camera names its files and reports each file's start and end
    (`CameraController.onFile`); the live pipeline reports the followed person's ID.
  - **Recorded self-service exercise, experimental** (`Features/RecordedExercise/RecordedExerciseSession.swift`,
    `RecordedExerciseViews.swift`): off unless *Settings › Recorded exercise (experimental)* is on, then chosen in
    each Follow Along setup (*Film me while I follow*). One camera for the files and the live pose; the TV shows the
    figure, a persistent REC / camera line and at most two choices made by hand (or by touch on the phone); the
    camera's picture only while getting into place. Ready → hands down (or 5 s) → recording confirmed → 1 s → the
    movement and its cue; one file per block, a pause ends it as a part, stepping out of view for 5 s pauses; the
    analysis queue waits for the session to end. Silent files, no microphone. Wired, type-checked against stand-ins,
    not run.
  - 47 new texts in three languages, 1 removed (1,988). Checks: exercise 91 (was 72), interaction 46 (new),
    recorder 53 (new), store 149 (was 138; section M); `recorded-ui-typecheck.sh` (new: the TV screens, the recorded
    exercise and the Exercise tab against stand-ins, now with UIKit's scene types, Observation and Combine
    publishers); `in-check-copy.sh` (new: the Linux checks in a copy with the two slow expressions split);
    `static-check.py` guards the new rules.
- **Checks**: `static-check.py` guards the new rules (no scoring from video, cited standards, safety-first flow,
  help page independent, Python reference tests); Linux harness and macOS checks updated for the new models.
- **Not compiled.** See `VALIDATION.md`.

# MoveGrow (unreleased changes before MoveWell)

- **Films and shared clips of the baby figure** (`Features/Story/Reel*.swift`, `Services/ReelExporter.swift`). A reel is a
  short film of the baby figure — never the video — cut from the album: a title, clips, an end card. One player, one
  preview and one MP4 writer draw the same picture (`ReelFrameView`), so what is seen is what is shared.
  - **Her week**, now on the general player. **A month**: *Play the month as a film* under a month card — up to five
    of that month's videos analysed in 3D (a marked milestone, else the video's busiest seconds), then what the month
    added up to. **Her first year**: on the Story page once at least two months between birth and twelve months have a
    video analysed in 3D — one three-second clip per month from that month's liveliest video, with her age, then a
    summary. The figure in the demo grew from newborn proportions; this one is her own videos' figure, as measured.
  - **Share the clip**: the last page of a film, and *Share the baby figure clip* in a video's 3D tab. The sheet previews
    the clip as it will be written, offers the baby's name on or off (on by default) and, for one video, the busiest six
    seconds or six seconds from where the video was paused. *Make the clip* writes an MP4 (720 × 1280, H.264, 20 frames a
    second, no sound) and then *Share* or *Save to Photos* (add-only, as for exported videos). Nothing is sent by the app.
  - **The video is never used.** The exporter draws the figure from the 3D track and does not open the video file or its
    sound; the static check fails if it does. For one video, *Attach the original video too* adds the original to the
    share, is off until the parent turns it on, and says that the original shows the baby's face and the home.
  - **Latest** card at the top of the Story page: the newest video analysed in 3D, as the baby figure through its busiest
    seconds, with the milestone marked in it or its date and age. A tap opens the video.
  - Not done: the demo's step counts and captions such as "9 steps in a row" (they need a step counter); the words in a
    film are the parent's milestone titles, weekdays, dates and ages. 20 new texts in three languages.
- **Story** — a third tab (`MoveGrow/Features/Story`) that shows what the album adds up to, from what is already in
  it: the milestones the parent marked and the videos' 3D tracks and movement summaries. Nothing is detected or
  judged here (`StoryData.swift`; the static check fails if these files read the movement checks).
  - **Find your baby's videos** (`FindVideosView`). MoveGrow does not look through the photo library. A short guide
    teaches the iPhone's own Photos app instead: search by the baby's name, "baby", a month, or add "video" to see
    only videos; name the baby in People & Pets so the name finds every photo and video of them; mark the wanted
    videos with the heart or an album; then **Choose from Photos** (the same picker as on Memories, up to ten at a
    time). Newer iPhones can also search by description. No read access to the photo library is requested — the
    system picker hands over only what the parent selects — and the static check fails if the code or the project
    asks for it.
  - **Her week** (`ReelPlayerView`, see the films below): the seven days up to today (or up to the latest video), cut together and shown
    full screen as the baby figure — a title, one clip per video analysed in 3D (a milestone marked in it, else the
    video's liveliest five seconds, from its review digest), at most five, then what the week added up to. A tap
    goes to the next clip; bars along the top show where it is. The figure sways gently unless Reduce Motion is on.
  - **Firsts** (`FirstsView`): the first time each milestone the parent marked appears (same title, whatever its
    capitals), with the baby's age that day and how often it was marked since. A tap opens the video at that moment.
  - **Records** (`RecordsView`): the most each movement measure reached in one of the baby's own videos — liveliest
    video, arms and legs busiest, a hand lifted highest, a foot lifted highest — with the date and age; a tap opens
    the video. Only her own videos against each other, and a note that how a video was filmed changes the values.
  - **Month cards** (`MonthCardsView`): one keepsake picture for each month of age that has a video — name, age,
    the baby figure in a pose from the busiest stretch of that month's liveliest video, the milestones marked that month, how much was
    filmed. **Share the card** exports it as a picture.
  - **Then and now** (`TimeMachineView`; also **Compare with another video** in a video's 3D tab): the baby figures
    of two videos in one view, laid over each other or side by side, each looping through the busiest six seconds of
    its own video (where her hands and feet travelled the most) and turned together with a finger. The earlier one is drawn pale and a slider fades between the two. Laid over each other,
    the earlier figure is turned to face the same way as the later one. Each figure is drawn at its own size — the
    analysis does not measure how big the baby is — and the screen says so.
  - What these do not do yet: find a "first" by themselves (first roll, first steps), name a crawling style, time
    sitting or count steps. Those need detectors that have to be developed and checked on real videos first.
  - 63 new texts in English, 简体中文 and Español. Not built yet: see the last entry of `VALIDATION.txt`.
- **The movement checks run silently** (`MoveGrow/App/DisplayPolicy.swift`). The rule engine still analyses every
  video and its results are stored, but nothing of them is shown: on the review screen the **Noticed** tab keeps the
  event navigation, the milestones and the possible milestones, without observation tiles, "checks clear" or doctor
  badges; check events are not on the timeline or named on the video; the Growth tab and its exported picture have
  no "Across recordings" patterns. Most thresholds are engineering priors tested only on synthetic tracks, and
  "nothing noted" reads as a reassurance the app cannot give. The code is kept behind the switch: a research build
  (compilation condition `MOVEGROW_RESEARCH`) shows everything as before. Results stay exportable: ⋯ → Files →
  **Check results (JSON, research)**. Settings → About movement summaries says that experimental checks run and are
  not shown. The static check fails if the shared project defines `MOVEGROW_RESEARCH` or the review screen reads
  check results without the switch.
- **"If something worries you"** (`MoveGrow/Features/Concern/ConcernView.swift`). MoveGrow is a journal first, so
  the page can be found but is never pushed: Settings → About movement summaries, the foot of the Growth tab (beside
  the CDC milestones link) and each video's ⋯ menu. It never depends on the analysis and says the same for every
  video: a worry is reason enough to ask the doctor; **Record now** (no tips, no framing check, no position to
  choose; the video is saved marked "for the doctor"); what a doctor may ask; general safety-net information from
  the rule book's parent-information sources, naming what a parent can see and what to do, not conditions. A marked
  video gets a card with *Share the video* and *Add a note*.
- **Is the phone still?** The motion sensors (no permission prompt) add one line of live guidance, "Hold the phone
  still, or rest it on a stand.", also shown while recording if the phone starts moving. Each recording made in the
  app stores how still the phone was (`CaptureSteadiness`). The limits in `SteadinessMeter` are defaults to calibrate
  on devices. The recorder's own tips and framing words are unchanged.
- **No implied norms**: the left–right gauges are one colour (no green zone, no gold or orange further out) and say
  "Even" instead of "Balanced" (相近 instead of 均衡); the Growth chart for left and right has a zero line only;
  "Typical hand and foot speed" and "Typical amount of movement" now read "… in each video". The due-date notes
  describe what the parent sees (ages are also shown as corrected age) rather than the checks.
- These four entries were written on the 3 November snapshot and merged onto this version on 24 November; they are
  not built yet (see the last entry of `VALIDATION.txt`). 43 new texts and 6 retired, in three languages.
- **Getting started** (`MoveGrow/Features/Onboarding`). Three layers, little of it up front:
  - **Welcome pages** before the baby profile on first launch, skippable, with the language menu on top:
    *Two ways to add a video* (record here, or choose from Photos), *The whole baby, in the middle* (two camera
    pictures, "not yet" and "all set", with the recorder's own words) and, with InstantHMR, *Analysed in 3D — no
    perfect angle needed* (the phone straight above or a little to either side). With the YOLO engine the third
    page is left out and the tips ask for a picture from straight above. Kept in **Settings → Getting started →
    How MoveGrow works**.
  - **In place**: the empty album shows the two ways as two buttons (Record, Choose from Photos). The first
    time the recorder opens, **Recording tips** fill the sheet before the camera starts, so the camera prompt
    comes with its reason; the first import shows them once before Photos opens. Along the bottom of the camera
    picture, three words — **Whole body · Hands & feet · Centred** — turn sage with a tick as each
    falls into place (the line of guidance under the picture still says what to do next).
  - **Always there**: **Tips** in the recorder's toolbar, **Recording tips** on the empty album and in Settings.
  - The pictures are drawn with the app's own baby figure (`BabyFigure`) kicking gently on its mat: no image
    files, light and dark, still when Reduce Motion is on.
  - The 3D page says what the analysis does (angles are measured on the baby's own body, not on the flat
    picture) and what it needs (all four limbs in view), and that the figure is an estimate from one camera.
    It does not say results are independent of the camera angle: that has not been measured.
  - 40 new texts in English, 简体中文 and Español; "Tap + to record a new video or choose one from Photos." is
    no longer used.
  - `Research/onboarding-preview`: a JavaScript port of `BabyFigure` (SVG output) with the same poses and
    views, used to look at the pictures before building. `Checks/linux/ui-typecheck.sh` type-checks the new
    screens and `BabyFigure` against a SwiftUI stand-in (`Checks/linux/ui`). Not yet built in Xcode: check
    the first launch, the recorder's first opening (tips, then the camera prompt), the first import, large
    text sizes, dark mode and Reduce Motion on a phone.
- **InstantHMR is the default pose engine** (3D, MHR body model; Medium model, 2-crop kinematic fit, up to 30 frames
  per second). YOLO26l-pose (2D) is the alternative in Settings → Pose engine and the fallback when the models are
  not in the build. Models are compiled at build time from `~/Downloads/coreml`. See `INSTANTHMR.md`.
- **Medium only**: the Small, Tiny and Nano models are no longer bundled or offered (no "Model size" setting).
  The build deletes copies left by earlier builds and fails if one is inside the project; videos analysed with
  them in development builds are analysed again with Medium automatically.
- **No quarantine attribute in the app**: compiled models and, in a new last build phase (*Strip Quarantine
  Attributes*), the whole app are cleared of `com.apple.quarantine`, which App Store Connect rejects (TMS-91109).
  An archive now stops if the InstantHMR models are missing (`INSTANTHMR_OPTIONAL=YES` to override).
- **Licences**: Settings → Open source & licences lists InstantHMR and MHR, with the full SAM License (required
  with the model weights) and Apache License 2.0 texts.
- **Privacy manifest** declares the system-boot-time API (reason 35F9.1) used for the analysis time estimate.
- Fixed: the 3D tab showed the kinematic fit as a model file name ("fit: InstantHMRFit2") instead of "2 crops".
- **Kinematics from 3D**: speeds, activity, elbow and knee angles, head direction and balance are computed from the
  3D track (no finger points). New: hip angle, lift of hands and feet, distance between the hands, leg pattern
  (together / alternating) and limb synchrony, in the review and the Growth tab.
- **3D tab** (after Kinematics) shows the analysis' 3D track as a baby figure following the video;
  **Export 3D data (JSON)** there or in ⋯ → Files. **Analyse again** per video or for all videos made with
  another engine.
- **Older videos are treated as new**: videos analysed with YOLO (or v1.0) are analysed again with InstantHMR
  automatically, from a clean slate; their earlier pose data and results are not used. Notes, dates and milestones
  are kept.
- **Choose videos to analyse again**: Memories → Select, tap the videos (or Select all), then **Analyse again**.
- **Baby figure**: the 3D pose is drawn as a soft, toy-like baby (big round head with a face, mint romper,
  chubby limbs; blue mittens and socks on the baby's left, coral on the right) on a mat or rug with soft
  shadows. Joints come from the analysis; only the body's thickness is drawn. The **Activity** card shows the
  same baby, each limb glowing by how much of the time it moved. Its build follows a baby's skeleton: a big
  skull with the ears low and back, a short neck, a trunk as wide as the baby's own shoulders and hips, and
  legs that leave the romper at the hip joints. A hand (or foot) next to the head no longer
  flickers in front of and behind it: it changes sides only when it clearly moves behind or back in front.
- **No skeleton by default**: none over the review video, none in the camera while recording (framing guidance
  stays), off in video exports unless chosen. **⋯ → YOLO pose** shows YOLO26l-pose's own 2D skeleton on
  request: it finds the baby for InstantHMR in every frame, and its keypoints are now kept with the 3D track
  (and in the 3D JSON) for comparison; the analysis does not use them.
- **Timeline under the video**: drag (or tap) to move through the video; observations and milestones are small
  coloured dots on it. The scrubber snaps to a dot when the finger is close (with a light tick), and the event's
  name shows on the video for a moment, then fades.
- **Smaller 3D view** in the 3D tab, with pinch to zoom (0.6–3×; tap the zoom badge or double-tap to reset).
- **Chinese and Spanish reviewed** for every new text (3D, InstantHMR, YOLO pose, timeline, selection), with the
  app's own terms (观察结果 / Observaciones, 姿态 / postura, Configuración, "video"); model sizes, the kinematic fit,
  InstantHMR error messages and the camera permission text are now translated too. Settings → Language switches
  between English, 简体中文 and Español at once.
- **Review screen in tabs**: Kinematics (the parameter timeline), 3D (the baby figure), Summary (activity, activity
  map, left and right, movement, joint range incl. hips in 3D) and Noticed (event navigation, observations,
  possible milestones).
  Time, frame stepping and speed stay above the tabs.
- **Simpler kinematic panel**: chips choose the track groups (speed and angles by default; lift and coordination in
  3D). The panel no longer reacts to touches while scrolling; **Hold to move** lets you drag through the video (on
  the panel with another finger, or by sliding along the button).
- **Progress while analysing**, also when a video is analysed again.
- **Standing** and **Walking** positions. Rhythm checks are skipped for them (upright movement is rhythmic by itself);
  posture checks still need "On back".

# MoveGrow 1.2 (build 3)

## Languages

- **English, 简体中文 and Español, switchable inside the app** (Settings → Language, also on the welcome screen), or "Same as iPhone".
  - The switch takes effect at once: screens, dates, numbers (decimal comma in Spanish), charts, the exported MP4 and PNG all follow.
  - The phone's own per-app language follows too, so the camera and Photos permission prompts match from the next launch.
- **Every visible text is translated**, about 420 interface texts in all, including errors, accessibility labels and the Live Activity.
- **The observation texts are translated too.** The rule book (names, messages, explanations, what to do) now has Spanish next to Chinese and English. So do the engine's own sentences (reasons a check couldn't run, notes, patterns across recordings).
  - Spanish messages use agreeing limb and side words and a decimal comma.
  - Stored results are re-rendered once after updating (engine 0.2), so older videos get Spanish too. The Python reference still renders Chinese and English only.
- Texts live in `MoveGrow/Localizable.xcstrings` and `MoveGrow/InfoPlist.xcstrings` (permission prompts). `Checks/l10n-check.py` runs inside the static check and fails when:
  - a text is missing a translation;
  - a placeholder doesn't match its key;
  - a SwiftUI text was left untranslated;
  - a rule lacks a language.

## Simpler screens

- **Decorative icons are gone.** Card titles, tiles, chips, menus, status lines, limb labels and observation tiles now use short words. Icons remain only on controls: playback, toolbar buttons, tabs and empty states.
- **Words where icons stood alone**:
  - limb pills read "L arm" / "左臂" / "Brazo izq.";
  - check counts read "5 checks clear" and "1 couldn’t run";
  - the position is a labelled chip;
  - the tracked ring shows its percentage;
  - import results are short sentences;
  - the processing pill says "3 videos ready" when done.
- Trend chips show signed changes ("+12 pts", "−0.05", "no change") instead of arrows. Rough dates read "about"/"约"/"unas" instead of "≈".
- Each Growth chart has a one-line explanation of what its numbers mean (units in words).
- **Videos without a title of their own** show "A little moment" in the app's language. Notes can now be saved without inventing a title.

## Growth charts as an image (PNG)

- A share button on the Growth tab opens **Export charts**. The picture on top is the image itself and follows every choice:
  - all six charts, or the one on screen;
  - the period (all, 3 months, 1 month);
  - points per video or per day;
  - the x axis by date or by (corrected) age;
  - whether to include milestones and patterns across recordings.
- The image is 1170 px wide, made for a check-up or for family. It contains:
  - a header with the baby's name and age, the dates covered and the number of videos;
  - each chart with its legend and first-to-last changes;
  - optionally the patterns across recordings and the milestones (with date and age);
  - a footer with the date and "not a diagnosis".
- **Share** sends the PNG; **Save to Photos** adds it (add-only access).
- Videos without a filming date are left out of trends, so they can't be placed wrongly. Rough dates are drawn as open circles.

## Import and processing

- **Batch import**: pick up to 10 videos in Photos, at most 20 minutes in total.
  - Videos are copied one after another, and each starts analysing as soon as it is in the album.
  - A video that would take the batch past 20 minutes is skipped. Originals in Photos are never changed.
- **Processing is a ring with time left**:
  - a floating pill above the album with a small ring and "3/10 · 4 min" (Liquid Glass on iOS 26);
  - tap it for a large ring with the percentage and time left;
  - each video shows the same ring until its review is ready;
  - on iOS 26, one system Live Activity for the whole batch (a continued-processing task the parent can stop).
- No video frames are drawn or converted while processing, so all the work goes to the analysis.
- **Every video is analysed at its own frame rate**, automatically: 24, 30, 60, 120 or 240 fps.
  - A ~15 fps first pass still makes the review appear within seconds; the remaining frames follow.
  - Older (v1.0) videos get the full-rate pass too. There is no longer a "Run detailed check" step or a Low Power Mode postponement.
  - Progress is per video across both passes, so each bar runs once from 0 to 100%.

## Review (modelled on RodentFlow's review player)

- The video stays on top; the skeleton is drawn from the player's own clock, so it moves smoothly with the video. Tap the video to play or pause.
- **Parameter timeline**: time on the x axis (m:ss ticks), one track per parameter, all sharing the playback cursor. The cursor marks each value at the current time with a dot. The tracks are:
  - arm speed and leg speed (left solid, right dashed);
  - elbow and knee angles;
  - left–right balance for arms and legs;
  - head direction;
  - overall movement;
  - tracking;
  - events (observations as bars, milestones as diamonds).
  - Curves are smoothed over about 1 s for display. Tap to jump; drag sideways to scrub, while vertical drags still scroll.
- **Navigation**: previous / next event with legend chips as the filter, frame stepping, ±5 s, and 0.25–2× speed.
- **Pictures instead of paragraphs**:
  - an activity body map (how much each limb moved);
  - left–right balance gauges for arms and legs;
  - elbow and knee range bars;
  - observation tiles.
- The earlier figures are kept below the timeline: the activity map (colour strips: tracking, four limbs, head, events, with the same cursor) and the movement curve card.
- Explanations, sources and the "share clip with your doctor" button open only when a tile is tapped.
- Removed: the summary paragraph, the "Movement clips" list (now on the Events track), "Recording details" and the pose-model label.
- The colours, cards and type follow the MoveGrow Research "baby in bloom" palette. Limb colours use its colour-blind-safe series.

## Growth: movement over days

- **"Movement over days"** charts the kinematic parameters across videos, or as the mean of each day, by date or by the baby's (corrected) age. The parameters are:
  - activity (% of time each limb moved);
  - median speed per limb;
  - left–right balance for arms and legs, with a ±0.2 "balanced" band;
  - elbow and knee range;
  - head-turn share left and right;
  - overall movement.
- Tap or drag on the chart to pick a point: its date, age and values appear, and a button opens that video's review.
- With nothing picked, chips show how each line changed from the first to the last point.
- Each video's summary is a few hundred bytes in the album index, so the chart needs no file reads. Videos analysed earlier are filled in automatically in the background.

## Dates

- **The filming date is read from the video**: the camera's own QuickTime creation date first, then the movie's. Placeholder dates (1904, 1970, the future) are ignored.
  - A video recorded in the app gets the recording time.
  - When an imported video carries no date (common after messaging apps), it is marked "Date unknown". The thumbnail shows a calendar badge, the review header shows **Add filming date**, and the import sheet says how many need a date.
- **Parents can set the date themselves** — tap the date in the review header, or use "Change date" / Edit. The choices are:
  - **Date**: a calendar day (the filmed time of day is kept);
  - **Age**: days after birth ("45 days old"), shown with the resulting date;
  - **Roughly**: "about N weeks old", "about N months old" or "sometime in a month".
- A card at the top of the sheet shows the date and age exactly as the album will. "Use the date from the video" goes back to the original.
- **Rough dates stay rough**: "Around Mar 2026" / "About 6 weeks old", "≈" on the thumbnail's age chip, and open circles (with a "≈ date" legend) in Growth.
- Age-based dates follow the birthday if it is corrected later. Exact days don't move.
- Changing a date moves that video's moments, and re-checks age-dependent observations (corrected age included).
- Thumbnails show the baby's age on the day ("12 d", "6 wk", "3 mo").

## Export as MP4

- A share button on the review screen opens **Export video**. Tap what to include:
  - the **skeleton**;
  - the **parameter charts** — arms, legs, elbows, knees, L·R balance, head, motion (pick any);
  - the **date & age** header;
  - **sound**.
- Then pick the whole video or a part (drag handles over a strip of how much the baby moved), and the quality:
  - Standard: 720 px wide, ≤ 30 fps;
  - High: 1080 px wide, the video's own frame rate up to 60 fps.
- The picture on top is a real frame of the export and updates with every choice. The line under it gives length, size in pixels and an estimated file size.
- **What the video looks like**:
  - a header with the baby's name, age, date and position;
  - the video with the skeleton;
  - the charts on the review screen's time axis, with a cursor that moves with the video;
  - the part still to come is faded, and the current values are printed beside each chart (L/R, degrees, speed, head direction);
  - lit L/R arm/leg pills show which limbs are moving;
  - a legend, units and "describes movement, not a diagnosis".
  - Portrait reports are 9 : 19.5, so they fill a phone screen; landscape videos get the charts underneath.
  - With only the skeleton and/or sound it is the plain video.
- **Export runs with a progress ring and time left.** Analysis pauses meanwhile, and the screen stays awake. Cancel any time.
- When it's done, the result plays in place. **Share** sends it, or **Save to Photos** adds it with its filming date, so it sorts correctly. Save to Photos uses add-only access and asks once.
- The choices are remembered for the next export. The file is H.264 + AAC MP4, which plays everywhere.
- The file name says who, how old and when: "MoveGrow Mia 45 days old 2026-02-24.mp4".
- The old "Skeleton clip" sheet (10-second clips) is replaced by this export. The original video and the pose JSON are still under the ••• menu.

## Under the hood

- **Review digest** (`MoveGrow/Motor/MotorDigest.swift`, stored as `<id>.review.json`, ~30 KB).
  - It is built from the same smoothed series, body frame, limb speeds and activity thresholds as the rule engine, so pictures and observations agree.
  - Opening a memory reads it instead of re-processing the track.

## Verification

- Linux: rule-engine parity, pipeline and digest tests (including the per-video summary), 52 date, language and export-layout checks, and 83 end-to-end store checks, including the summary backfill and video dates (`bash Checks/linux/run.sh`).
  - The date checks cover days old, about N weeks/months, sometime in a month (never before birth or after today), exact days, labels, corrected age, migration of older albums, and QuickTime date parsing.
  - The store checks cover dates following a birthday edit, moments moving with their video, observations re-checked for the new age, and imports with and without a date in the file.
  - The export checks cover canvas sizes (1080×2340 portrait, 1920 wide landscape, plain video), chart placement, the time→x mapping, frame rates, size estimates, file names and the values printed beside the charts.
  - The export's look was drawn from the layout code and a fixture's real data (`Previews/export-preview.png`).
  - The digest tests use synthetic fixtures with a known answer: a fixture whose left arm moves less gives balance −0.49, and a fixture whose head is mostly turned right gives 96% right.
- An independent reviewer checked the new screens against the iOS SDK. They found no compile errors, and these runtime findings were fixed:
  - Seeks now wait until the video is ready.
  - The playback clock is observed only by the cursor, read-out, navigator and skeleton, so the review screen no longer redraws 12 times a second.
  - The parameter tracks are drawn only when their data changes; only the cursor layer follows playback.
  - Scrubbing is tap or sideways drag, so vertical scrolling still works.
  - Segment playback starts after its seek lands.
  - The 20-minute budget counts only videos actually added.
- A second independent review covered the date sheet and the MP4 export against the iOS SDK. It found no compile errors. These runtime findings were fixed:
  - A read that fails mid-export is now an error, never a shortened file reported as "Ready". Statuses are re-checked before the file is finished.
  - The background time requested for an export is always handed back.
  - When that time runs out, the export says so, instead of quietly going back to the start.
  - Whole-video exports end at the last video frame, so there is no black tail where the sound runs longer.
  - Sound is used only when both the reader and the writer accept it.
  - The first sound buffer of a part is kept.
  - Frame colours pass through unchanged.
  - The range handles no longer jump when touched.
  - The date pickers start inside their ranges.
  - File names leave out an unknown date.
- Languages:
  - `Checks/l10n-check.py` (run by `static-check.py`) confirms all 423 texts exist in all three languages, that every placeholder matches, and that no bare UI text is left.
  - A native-level review of the Chinese and Spanish texts led to fixes:
    - shorter Spanish chips;
    - "App" in Chinese;
    - "这项检查" instead of rule-book jargon;
    - softer Chinese rule names that no longer say "always";
    - Spanish agreement and idiom in several rule explanations;
    - one term per idea ("fragmento", "médico").
  - A code review of the language switch and the PNG export found no compile errors. These runtime findings were fixed:
    - String Catalog symbol generation is off (it could clash on keys that differ only in case);
    - the welcome form keeps what was typed when the language changes;
    - dates use the app's language with the phone's own region settings;
    - Spanish numbers always use a decimal comma, like the observation texts;
    - the PNG is encoded off the main thread, saved from its file, and capped at 24 milestones;
    - a language chosen in iOS Settings → MoveGrow is adopted at launch;
    - export file names leave out the corrected age in every language;
    - chart choices survive a language change.
  - The Growth export's look in Chinese, drawn from the real catalog and fixture data, is in `Previews/growth-export-zh.png`.
- The SwiftUI screens and the AVFoundation export have not been compiled. Build in Xcode first (`bash Checks/check-on-mac.sh`), then export a portrait iPhone video (HDR if possible) and a landscape one, once whole and once in part, with sound.
  - Check that the colours, the skeleton's alignment and the A/V sync match the review screen.

# MoveGrow 1.1 (build 2)

## What parents notice

- **First results in seconds.** Analysis now runs in two passes. The quick pass (~15 fps) produces the summary, milestone suggestions and posture checks. The detailed pass (30 fps) then adds the fast-rhythm checks. A new recording's quick pass jumps ahead of any older video's detailed pass, so a fresh video never waits behind an old one.
- **Live progress with time left**, both in the memory and as a small ring on album thumbnails. A haptic plays when results arrive.
- **Keeps going after you leave the app.**
  - On iOS 26, a recording's analysis continues as a system background task, shown with progress.
  - On earlier iOS versions, it uses the usual short background extension.
  - Remaining work is checkpointed. It resumes the next time the app opens, or while the phone charges.
- **Analysis pauses while the camera is open**, so recording and the live skeleton stay smooth.
- **"What the camera noticed"**: observation cards from the bundled rule book (`MoveGrow/Motor/Resources/rules.json`). Each card offers:
  - tap-to-replay segments;
  - "why this is mentioned · what you can do", with published sources;
  - sharing a passthrough clip with a doctor, for findings worth discussing;
  - honest "checked" and "couldn't check" lists.
- **Baby's position** (on back, tummy time, held, sitting, other) is chosen before recording and can be changed later. Changing it re-runs only the rules, which takes well under a second; the video is not re-analysed.
- **Corrected age** for babies born two or more weeks early. Add the due date in Baby profile; checks then use corrected age until 24 months.
- **Across recordings** on the Growth tab: observations that recur over several videos.
- **Settings** now shows storage used and can run detailed checks for older videos.

## Speed

Speed comes from four changes:

- **Direct Core ML runner (`PoseNet`).** It uses the same YOLO26l-pose model and the same post-processing, without rendering an annotated image for every frame.
- **Smaller decode.** Frames are decoded at ≤960 px on the long side (the model sees 640 px).
- **Overlapped decode and inference.** They run on two threads with a 4-frame bounded queue between them.
- **Cheaper brightness check.** Lighting is sampled on the CPU from about 4,000 pixels in the body region, instead of a Core Image render per frame.

Other speed details:

- Frames are analysed at most at 30 fps. That places the Nyquist limit at 15 Hz, above the 4–14 Hz rhythm band. Analysing 60/120/240 fps imports at full rate would only multiply the work.
- The camera records 30 fps HEVC with exposure capped at 1/60 s, which keeps quick limb movements sharp. HEVC is about half the size of H.264.
- The model is pre-loaded in the background at launch.

## Storage

- **Binary pose tracks** (`<id>.raw.mgpose`, `<id>.mgpose`) replace pretty-printed JSON.
  - About 240 bytes per frame; decoded in milliseconds.
  - Format: `Research/motor-rules/motor_rules/mgpose.py`.
  - Research JSON is generated only when exported, from the share sheet.
- **Album index** (`album.json`) is published in memory immediately. A background queue writes it atomically and coalesces bursts of writes, so a tap never waits for the disk. It is flushed when the app goes to the background.
- **Thumbnails** are made right after saving and decoded off the main thread at display size (ImageIO, memory cache).
- **v1.0 memories** are migrated in place: the JSON tracks are verified, then removed. Their observations are computed from the stored 15 fps data. The detailed pass for old videos runs on request.
- **Robustness**: NaN/∞ metrics are stored safely, and the decode → infer pipeline stops cleanly on cancellation.
  - If the model is unavailable (for example in the background), the pass stops and retries later. The frame is never stored as "no body".

## Rule engine

- `MoveGrow/Motor/*` is a Swift port of the Python reference in `Research/motor-rules`.
- `swift test -c release` checks parity on 16 synthetic fixtures (status, severity, metrics, events).
- Research-status rules run only in the Python reference, not in the app.
- Results store a rule-book fingerprint. After an app update ships new rules, observations are recomputed from the stored tracks, without re-reading the videos.

## Verification status

Done on Linux:

- Rule-engine parity tests (`swift test -c release`).
- `bash Checks/linux/run.sh`, which builds the app's analysis, storage and queue code against small stand-ins for UIKit/AVFoundation/BackgroundTasks and runs:
  - unit checks;
  - a two-pass pipeline test;
  - an end-to-end test of the analysis queue (69 checks). It covers pre-emption, checkpoint/resume, background suspension and the watchdog, deletion during analysis, orphan cleanup, legacy migration, retry, rule-book updates, position changes and background tasks.
- An independent review of the Apple-framework code. Its findings are fixed.

Not yet done: an Xcode build, a simulator run and on-device testing. Run `bash Checks/check-on-mac.sh` on a Mac, then test on an iPhone. Before release, confirm App Store positioning: the observation cards suggest talking to a doctor, but the app stays descriptive.
