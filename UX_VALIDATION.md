# MoveWell — UX engineering roadmap: baseline and validation

MoveWell is the working name of the product now called **MoveYears · 常动** (2026-11-29).

For *MoveWell — Three High-Impact UX Engineering Projects* (2026-11-27): (1) action-first information design and
accessible reading, (2) continuous navigation and responsive rendering, (3) one exercise screen across phone, iPad
and TV. What was measured before the change (PR0), what is checked in this tree, and what must be done on devices
before any of it counts as validated. Built on branch `tv-remote`, uncommitted. Nothing here has been built in Xcode
or run on a device. The rows are in `IMPLEMENTATION_CHECKLIST.md` (first section).

## 1. Baseline before the change (PR0, 2026-11-27)

The tree before this round (the TV / recorded-exercise round, as delivered) was checked on Linux with Swift 6.0.3 and
Python 3, the same way as after it:

| Check | Before | After (this round) |
|---|---|---|
| `Checks/static-check.py` | pass (142 Swift files) | pass (156 Swift files; new rules: readable colour pairs, one root sheet and no guessed delay, Follow Along above the language boundary, the projection and its tokens, the figure's readiness, the camera-stall pause, the practice) |
| `Checks/l10n-check.py` | 1,988 texts | 2,030 texts, three languages; 6 keys no longer used removed |
| `Checks/contrast-check.py` (new) | — | 114 colour pairs (light, dark, Increase Contrast, pressed, the TV screens) |
| `Checks/linux/run.sh` (via `in-check-copy.sh`) | unit 47 · exercise 91 · pipeline OK · interaction 46 · recorder 53 · reliability 113 · protocol 24 · store 149 | unit 47 · exercise 107 · ux 52 (new) · pipeline OK · interaction 46 · recorder 77 · reliability 117 · protocol 24 · store 149 |
| UI type-checks against the stand-ins | exercise 9 files · recorded 17 · ui · touch | exercise 15 · recorded 24 · ui · touch — all with `App/UX` |
| `check_viewer.py` (headless Chrome) | pass | pass, with the page's readiness answer |
| `ProtocolLibrary` compiler checks | pass | pass (unchanged) |

After the upper-body round (2026-11-27): `static-check.py` pass (161 Swift files) · texts 2,076 · `run.sh`: unit 60 ·
exercise 124 · ux 73 · recorder 84 (the rest as before; see `VALIDATION.md`) · `check_viewer.py` pass with the canvas check.

After the lens and stamp-card round (2026-11-27): `static-check.py` pass (160 Swift files) · texts 2,068 · contrast 166
pairs · `run.sh`: see `VALIDATION.md` · ux 71 · exercise 121 · type-checks: exercise 17 · recorded 28.

After the far-view round (2026-11-27, the same day): `static-check.py` pass (157 Swift files; new rules for the camera
feed, the pose queue and the spoken setup advice) · texts 2,041 · contrast 130 pairs · `run.sh`: unit 47 · exercise 107
· ux 58 · pipeline OK · interaction 46 · recorder 77 · reliability 117 · protocol 24 · store 149 · type-checks:
exercise 15 · recorded 25 (with `Live/LiveCameraView.swift`) · ui · touch.

Found while measuring the baseline, fixed in this round:

- **Unreadable filled buttons in dark mode.** The system's `.borderedProminent` draws its label in white whatever the
  tint: 3.4:1 on dark-mode sage (`#76936F`), about 1.2:1 on dark-mode ink (`#F3EDE6`) — the tests' *Done*, *Turned*
  and *Stop* buttons. 50 buttons now use `.uxFilled` / `.uxFilled(.ink)`, whose label colour suits the fill.
- **Sage text on soft sage** (3.46:1 in dark mode) in five chips and badges: now `uxOnSoftAccent`.
- **The recorded exercise's summary could fail to appear**: the run view read `session.closed` from an object held in
  `@State`, which SwiftUI does not observe; it now follows the projection's `closed`.
- **Losing a running Follow Along session to a redraw**: the cover was presented inside the tab tree that a language
  change rebuilds (`.id(language)`); it is now presented by the scene.

### Baseline still to capture on devices (before comparing anything)

On the oldest supported iPhone and a recent one, Release build, the same album sizes (0 / 50 / 200 recordings),
thermal state and power settings for before and after:

1. **Screenshots** of the Exercise and Checks landings, a result page with a pending review, a stopped result and a
   video estimate, Settings, and Follow Along (Get ready, moving, rest, paused, summary) — at the default text size
   and at AX5, light and dark, Increase Contrast on and off, compact iPhone and iPad split view.
2. **Task timings** (stopwatch or screen recording, 3 tries each): find and start a saved routine; start a camera-free
   exercise without a profile; import ten videos and open the processing panel; open a result that needs review and
   say what "needs review" means; switch the language during a routine's setup.
3. **Instruments** (Points of Interest + Time Profiler + SwiftUI + Core Animation + Allocations + Energy Log), on the
   build before this round and on this one: the signposts below, p50/p95 with sample counts and outliers, cold and
   warm separately.

## 2. What the signposts measure

All local (`Services/Perf.swift`); fixed names, nothing personal, nothing logged. An interval ends with one of three
outcomes (`end`, `cancelled`, `failed`), so a trace pairs every start.

| Name | Kind | Where | Read it as |
|---|---|---|---|
| UX action accepted | event | a root sheet accepted (`PresentationCoordinator`), a Follow Along setup opened (`ExerciseWorkspaceState`), a stage action accepted by the session (`FollowAlongSession.command(_:shown:revision:)`) | tap → accepted; compare with the touch in the trace for "tap to acknowledgement" (target p95 ≤ 100 ms) |
| UX destination visible | event | the Exercise tab, a result page, the Follow Along setup appearing | navigation → first appearance (target p95 ≤ 250 ms warm). A signpost is not a drawn frame: confirm with Core Animation |
| UX renderer request → ready | interval | `ExerciseViewer`: another exercise asked of the page … the page's answer after its next drawn frame | warm figure switch; `cancelled` = superseded by a newer request, `failed` = the page's process ended or the load failed |
| UX renderer ready | event | the page's answer accepted | — |
| UX import presented | event | Photos selection handed to the importer (no sheet opens) | with Photos closing, no second presentation must follow |
| UX phase projected | event | the exercise screen's projection changed | should follow transitions, demonstrations, cues and choices — not the 250 ms ticker or the camera frames |

## 3. Device and TV acceptance (not done)

Each item names the roadmap's acceptance criterion it settles.

**Reading and actions (1.5)**
- A saved, pinned routine reaches Follow Along's setup in one tap from the Exercise tab, and starts only on *I'm
  ready*; the camera never starts without the separate *Film me* choice (the experimental setting on).
- AX5, compact iPhone and iPad split view: no clipped essential text, no overlapping controls, no horizontal scroll in
  instructions; VoiceOver reaches every action (the landing's button, the status badges, *Read more*, the stage's
  actions, the rest countdown read when reached and not announced every second).
- Contrast on the device: sample the real rendered colours (Accessibility Inspector, light/dark, Increase Contrast)
  for the filled buttons (default, pressed, disabled), the chips, the status badges and the TV screens. The script
  measures the hex values, not the rendering.
- Formative study (5–8 older adults, consent): first click and time to the primary action within 5 s; explaining
  *saved* vs *analysed* and *needs review*; report raw counts.

**Navigation (2.6)**
- Tabs and the language: a search, a filter, a selected exercise or routine survive a tab switch and a language
  change; a running Follow Along session survives a language change made in another window (iPad) and keeps the
  language it started with until it ends.
- The root's sheets: Settings tapped while another sheet is up does nothing; a double tap opens one sheet; the tips →
  Photos chain opens Photos only after the tips are gone; Photos cancelled opens nothing; ten videos imported show the
  pill, and a failed or too-long video keeps the pill (with its reason) until the panel is opened.
- No duplicate or conflicting presentation in 50 repetitions of each (UI test or by hand).

**Rendering (2.5, 2.6)**
- Warm figure switch (iPad split view, a routine's rest): never the previous exercise under the new name; the
  placeholder at most a few frames; `UX renderer request → ready` p95 per device.
- Kill the web content process (Debug: `kill` the WebContent pid): the placeholder, then the figure again; Follow
  Along keeps time. A failed page load (rename the page in a Debug build): *Try again*, and a moving session pauses.
- A 30-minute recorded session: no memory growth, no renderer restart loop, no lost file.

**Hands-free exercise on a TV (3.7)**
- AirPlay and HDMI, Follow Along and the recorded exercise: connect and disconnect at Get ready, while moving, at a
  rest and during saving — the session pauses, nothing resumes by itself, the camera and the files are untouched,
  the phone shows its status or its own session screen, and the TV shows the same session again on reconnecting.
- The practice: first recorded session offers it; one side, release, the other side; *Skip the practice*; Settings
  offers it again. Left / right / either hand and the four hold times change what the hand needs, and the session
  record keeps the profile used.
- Camera stall (cover the lens does *not* stall it; stop frames in a Debug build or with heavy thermal load): a moving
  exercise pauses within about 3 s, says why, and waits for the person.
- Setup advice: one correction at a time, no flicker between two; *Waiting for the camera…* with no frames; *Good*
  only after it held.
- Readability at 2 m and 4 m on two real TVs (overscan, room light); REC only after the camera confirmed; saving,
  saved and not saved as the files are; voice and captions agree, no doubled speech.
- Ordinary Follow Along with no profile, camera, microphone or pose; demonstration counts and outcomes unchanged.

**The person live beside the figure (2026-11-27)**
- Follow Along on the phone: the camera prompt the first time; the person in the right pane as in a mirror (raise the
  right hand: it rises on the pane's right), the skeleton on them, the figure beside; in landscape, three columns.
- *Show me* off in the setup or with the session's button: the figure alone, remembered next time; on again.
- A TV connected: the phone becomes the remote and the camera stops; *Use this phone's screen*: it starts again.
- Camera denied: the pane says how to allow it, the session goes on. Nobody in view for 4 s: how to stand the phone.
- Heat and battery: a 20-minute routine with the figure and the camera at once, the phone on a stand.
- Recorded exercise: the person live beside the figure during each exercise, on two TVs and on the stand.

**Upper body at a table, the deck, the figure after a TV (2026-11-27)**
- A routine of seated neck and arm exercises, recorded, the person at a table and the phone leaning against something
  on it: the setup says nothing about the feet or the tilt, reaches "Good: your head, shoulders and hands…", the hand
  choices work; at about a metre with the ultra-wide lens. A routine with a standing exercise asks for the whole body.
- A correction left unfixed is said three times and then only shown; a slight tilt or off to the side, once.
- The deck: Begin / Pause / Next as the tall primary, the others beneath, on an iPhone SE, a 6.1" phone and a Pro Max,
  default text and AX5; as the remote; the hand-choice pads on the stand and on the TV; the progress pips.
- The figure: a Follow Along session on the TV, then AirPlay off, the HDMI cable out, *Use this phone's screen* and
  *Show on the TV* — never stretched, never squashed; the same in explore after a rotation and in iPad split view.

**The lens, the front camera and the stamp card (2026-11-27)**
- Lens: on an iPhone with an ultra-wide lens, the tests, Record and the TV sessions film with it (0.5×); the setup
  check's distance and *Come closer / Step back* still agree with a tape measure at 1.5, 2 and 3 m; the picture is
  sharp and bright enough at 2–3 m in an ordinary room. On a phone without one: the wide lens, as before.
- Front camera: the recorded exercise and the tests on your own started without a TV film with the front camera; the
  file and the review player are upright and not mirrored; raising the right hand moves the right wrist and the right
  pad; Center Stage stays off on an iPad. Started with a TV: the back camera. Connecting or removing the TV during the
  session does not change the camera.
- Stamp card: tick and untick big rows, *Stamp today* (the stamp lands; none with Reduce Motion; a success haptic), the
  week's stamps; the stamp card from *This week*: month arrows stop at the 60 days kept and at this month, a day shows
  its exercises; AX5 (the tiles stack) and VoiceOver (rows read as switches, days as dates with their stamps).
- TV: the session ends on the results board (no routine title) on two TVs, read at 3 m.

**The far view and the camera's picture (2026-11-27)**
- Delay: film a running stopwatch held in front of the camera together with the screen showing it — the phone, the TV
  over AirPlay, the TV over a USB-C / Lightning to HDMI cable. Before: the pose pipeline's picture (about 7 a second, a
  pose model's time late). After: the camera's own frames. Report the median and the worst of 20 readings each.
- The picture upright and mirrored on the phone and on the TV, in portrait and in a landscape test (the phone turned);
  the skeleton on the person, the wrists glowing only while a hand is raised for a choice.
- The pose rate is unchanged with the model on its own queue (compare the live results a second, before and after, on
  the same phone); no "frame pool" or dropped-frame warnings in the console; memory flat over 30 minutes.
- Read at 2 m and 4 m, on two TVs and on the phone on a stand: the phase band, the exercise's name, *2 / 3*, the rest
  countdown, the setup banner, the two edge pads and the hint between them; older adults asked what the screen says.
- Spoken corrections: one at a time, not repeated faster than every 4 s (recorded) / 5 s (unattended), not over another
  voice, VoiceOver instead of the voice when it runs; *Good* said once.

**The simpler pages (2026-11-28, second round; not done)**
- Before and after, on the same phone: taps and seconds from a cold launch to the figure moving (the plan's next
  session): four taps and a scroll before, three taps and no scroll expected now. Screenshots of the Exercise tab, the
  setup and the Checks home at the default and the largest text size, light and dark.
- Today's card: do people start from it without being told? When a routine is pinned and a plan is in use, is it clear
  why the routine is shown (and where the plan went)?
- The two rows under this week: is *Exercise library* where people look for one exercise? Is the back button at the
  top left found (there is no swipe back between these pages)?
- The setup's *Options* row: do people who want a slower pace find it? Is the one line of choices read?
- The Checks home: someone who comes for one test (a chair stand) — do they open *Video tests* without help? Does a
  group that stays open make the page too long again?
- Records: are the videos and the trends both found? Is *Trends* expected under that word?

**The start count, a continuous session, the plans (second round, 2026-11-27; not done)**
- At 2 m and 4 m: the count's digits and the exercise's name during *Starting*; the rest's countdown with *Next: …*
  and *It starts by itself*; the two pads *+30 s rest* and *Start now*.
- Older adults: is three counts (2.1 s) enough to lower the hand and get ready? Is five (the first exercise of a
  continuous session) too long? Is a five-second rest after a skipped exercise understood? Adjust
  `RecordedExerciseSession.counts`, `firstCounts` and `FollowAlong.minLead` from what they need.
- The plan card at the top of the Exercise tab: found without help; *Session 2 of 3* understood as a suggestion, not
  an obligation; the stamps of the week read as the person's own marks.
- The movement card under a video and the trend chart: what a person takes *62° to the left* and *Too small to tell*
  to mean; whether "video estimate" is read as a measurement of their health (it must not be).

**A test's result, the album and the coach (2026-11-28; not done)**
- Does a person find what the arm test measured without help — on the tile, under the video, in *Movement record*?
  What do they take *Elbow, most bent to straightest: 62° to 171°* and *described, not graded* to mean? Does the
  list by date read as a record for the doctor, or as a verdict on them (it must not)?
- The label bar under a test's video at arm's length: the parts' names on a small phone; the … for an instruction.
- The seated figure: is "its legs are not the person's" understood, or is the figure taken for what was filmed?
- *Arrange recordings*: is the menu found; do *By training plan* and *By exercise* match how people look for a video?
  By plan, the exercises are rows that open (third round of 2026-11-28): are they seen as something to tap; with
  several closed rows, do people think their videos are gone; would they rather find everything open?
- The hand and foot curves (third round): is "each dot is one movement counted" understood; does a clinician read
  the decrement and the hesitations off the curve as off the video; is "100% = the palm's length" clear, or read
  as a score out of 100 (it must not be)?
- The coach, with older adults: are the sentences short and slow enough to follow while moving; is three reminders
  an exercise welcome or tiring; is anything heard as criticism; in Chinese and Spanish, do the pictures ("a pencil
  between the shoulder blades", "back pockets", "two panes of glass") make sense, or need local ones?

**Colour by function, the name and Siri (2026-11-29) — nothing below has been done**

*Build first.* `App/Voice/AppShortcuts.swift` has only been type-checked against a stand-in for App Intents written
from Apple's documentation. Xcode extracts the intents' metadata at build time; a phrase, a parameter or an
availability it rejects shows there and nowhere else. To look at in the first build: `supportedModes` (iOS 26 and
later, inside `#if compiler(>=6.2)`) beside the deprecated `openAppWhenRun` kept in an extension for iOS 17–25 —
Apple's documented pattern, but untried here; `@Parameter(title:requestValueDialog:)`; `SiriTipView(intent:isVisible:)`
and `ShortcutsLink()`; whether Xcode rewrites `AppShortcuts.xcstrings` (it owns that file's shape — keep the
translations if it does). `RootView`, `ChecksHomeView` and `ProgressTab` were compiled only as copies of their
changed lines.

*Colour.*
- On the device, light, dark and both with Increase Contrast: the three pigments side by side on the tab bar and on
  the welcome's first page — are they three, at a glance; is vermilion "a red" or "an orange" on this screen; does
  indigo read as a colour or as black in dark rooms and outdoors.
- With the system's colour filters (Settings › Accessibility › Display & Text Size › Colour Filters: protanopia,
  deuteranopia, tritanopia) and in greyscale: every function still found by its symbol and name; the caution (amber,
  triangle) not taken for Exercise; the far view's five phases told apart from across the room; the fall alarm
  unmistakably another state. The filters are Apple's simulation and the script's is Machado's: they need not agree.
- **With people who have a colour vision deficiency** (at least protan and deutan): the same tasks. A simulation
  is not a person; this is the check that counts.
- The tab bar's tint when the tab changes (iOS 17, 18, 26, 27: the selected tab's own pigment, no flash of
  another); a sheet opened from each tab; Settings and the profile opened from each tab keep that tab's colour.
- Switches, sliders, pickers and links inside each function take its pigment; in dark mode, the knob of a switch
  against a light pigment.
- Sample the rendered colours (Accessibility Inspector) for each function's filled button (default, pressed,
  disabled), chip, badge and soft fill: the script measures the hex values, not the rendering.

*Pages.*
- Smallest iPhone, iPad split view and AX5 text: the symbol chips scale and never squeeze the title; the welcome's
  first page fits without scrolling at default size and scrolls at AX5; no title truncated now that titles are sans
  bold (they are wider than the serif was).
- The bundled 3D pages inside the app (WebKit, not Chrome): the library in vermilion, the test guide in indigo,
  light and dark, three languages.
- The app icon at every size on the home screen, in Spotlight and Settings; iOS 18+ dark and tinted icons (only the
  one image exists).

*Siri, in English, 简体中文 and Español (the iPhone's language, not the app's).*
- Each of the seven shortcuts by its first phrase and by one of the others; each of the five tests and three guided
  checks by name; "Start a test in MoveYears" → "Which test?" → an answer. In Chinese: is "常动" heard as the app's
  name (two common syllables — if not, try the alternative names "MoveYears" / "Move Years", or change them).
- From the lock screen, with the app closed (cold start), in the background and in front, on each tab.
- Nothing starts: today's exercise stops at Follow Along's setup; a test at its safety questions (and is the day's
  next trial, not always the first); a guided check at its first step.
- Refused, with the reason spoken and nothing changed on screen: during a test, Follow Along (phone and TV), the
  recorder, an import, an alert, Settings, the profile sheet; before the welcome is finished; with no profile (the
  tab opens and asks for one; nothing over it).
- A refused command: the system brings the app to the front before the intent runs, so the app comes forward and
  shows what was already there; is the reason spoken (and shown) clearly enough that this is not taken for a fault?
  From *Settings › Siri* itself a phrase is refused (Settings is a sheet); the page says to close Settings first —
  is that read?
- A request never opens late: ask, then put a sheet up within the 20 s — nothing opens when it is closed.
- iPad with two windows; a TV connected (the TV's window must not count as "something is up", and must not hide
  that something is).
- The Shortcuts app lists the seven with their names and symbols; Spotlight offers them; *Settings › Siri* shows
  the phrases in the iPhone's language.
- With older adults: are the phrases what they would say; which do they try first; is a refusal understood.

*The name.* The home screen in each language (MoveYears, 常动); the permission prompts; an exported video's
watermark and file name; the PDF report's footer; the share sheet's titles. Decided on 2026-11-29, before the first upload: the bundle ID
`com.ziqingshi.moveyears` (it cannot change after it) and the repository and its pages, `seesaw-earth/MoveYears`
(the app's Settings link to them). Before release, publish them, and check that the App Store names are free and that *MoveYears* and *常动* can be used as marks.

**Analysis when asked, and the export for the Mac (2026-11-29, second round) — nothing below has been done**

*Build first.* `MemoryDetailView`, `ResultViews`, `ProcessingViews`, `ExchangeGather` and the changed lines of `RootView`
and `ProgressTab` are compiled by Xcode only (the last two also as copies of their lines). `ShareLink(item:)` with a
folder's URL and `.fileMover(isPresented:file:)` were type-checked against stand-ins written from Apple's
documentation.

*Analysis when asked.*
- With the switch off (as installed): record a video, import three, do a timed test, film an exercise session — after
  each, nothing is analysed, the processing pill does not appear, and what the screen says is true (the ten places:
  the session's summary and the line under REC, the tests' "Recorded.", the import's button and note, the end of the
  tests done on your own, Settings › Pose engine).
- *Records*: the card lists today and the other days with videos to analyse, newest first, three before "Earlier
  days"; **Analyse** on a day queues exactly that day's videos, oldest first; the count goes down as they finish; the
  card goes when nothing is left; a day whose only unfinished video failed is not listed, and that video says
  *Analysis didn't finish · Retry* on its page.
- One video: *Not analysed yet · Analyse* on its page; *Analyse this video* on its test's result, and the estimate
  appears there when it is done.
- Ask for a day of ten videos and lock the phone: the Live Activity (iOS 26+), the notification when finished (if
  turned on), nothing announced for videos that were not asked for. Let iOS stop it half-way, then charge: it carries
  on without being asked. Force-quit half-way and open again: it carries on.
- The switch: on — a new video is analysed at once, as before; off while a long video is analysed — it stops within
  seconds, keeps its first results, and is listed again with its day.
- A day around midnight (a session from 23:50 to 00:10), and after travelling to another time zone: which day each
  video is listed under, and is that what the person expects.
- **With older adults and their families**: is "Videos to analyse · Analyse" understood without help; do they expect
  the videos to be analysed by themselves; do they find a test's estimate missing and know why. Measure, on the same
  phone, battery and warmth over a day with the switch off and on.

*The export for the Mac.*
- A week with recorded sessions, tests and stamps: the days listed with what they hold; *Last 7 days*; each of the four
  switches changes the size shown; **Make the folder** — the progress, *Stop* half-way (nothing is left: check the
  app's temporary folder), then to the end. In a Release build: the time for 1 GB and for 5 GB of video.
- Free space on the phone before, during and after: the copy inside the phone should be a clone (no extra space);
  if it is not, a 5 GB export needs 5 GB free, and the page should say so before it starts — it does not.
- **AirDrop to a Mac**: does the share sheet take a folder of several gigabytes; does it arrive as a folder or a zip;
  run `python3 Scripts/read-exchange.py "<folder>"` on the Mac — it has to say WHOLE. The same for *Save to Files* to
  iCloud Drive, to "On My iPhone" and to a USB drive, and for a cable (Finder).
- Open `diary.json` on the Mac with the person: is it their week — the stamps, the sessions, the videos under the
  right days.
- Leave the page with a folder ready and come back: the folder is gone from the app's temporary place, the choices
  are not remembered (nothing is chosen for the person).
- An export interrupted by a call, by locking the phone and by leaving the app for a minute.
- With the person: do they understand what "for the Mac version, which is in preparation" means for them today, and
  that the folder holds videos of them and health records.

## 4. Limits

- The Linux checks run the pure parts for real (the landing choice, the root's modal rules, the workspace, the
  projection and its tokens, the stall watchdog, the setup advice, the hand preferences, the result statuses) and
  only type-check the screens against stand-ins: they say nothing about layout, WebKit, the TV, or timing on a device.
- The page's readiness answer is checked in Chrome, not in iOS's WebKit.
- The UI tests the roadmap asks for (first use, saved routine, missing routine, no profile, review pending, large
  text) need an Xcode UI test target, which this project does not have yet; adding one is a project-file change to make
  in Xcode.
- Processing progress is not coalesced: it was not profiled, and the roadmap asks to profile first.
- The typography for the phone on a stand and the TV are starting points (`UXReading`), not verified sizes.
- The colours (2026-11-29) were chosen and checked as numbers: WCAG contrast and a simulated colour vision deficiency
  with a distance in OKLab. No screen of the app was rendered, so nothing is known about how they look together on
  a page; the preview image delivered with the change is a drawing in the app's tokens, not a screenshot.
- The exchange folder (2026-11-29) is checked on files a few megabytes long, on Linux, where a copy is a copy. How
  the iPhone copies gigabytes of video (a clone or not), how long the plain-Swift SHA-256 takes there, and what the
  share sheet does with a large folder are not known. No Mac app reads the folder: the contract has one writer and
  one independent reader (a Python script), and no second implementation that uses it for anything.
- The App Intents stand-in (`Checks/linux/ui/AppIntents.swift`) is this project's reading of Apple's documentation:
  it catches a misspelt type or a missing requirement of the protocols it models, and nothing about what Siri does.
