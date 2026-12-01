# MoveYears exchange folder — `moveyears.exchange/1`

A folder the iPhone app writes when the person asks (*Settings › On this device › Export for the Mac*, or *Records ›
Trends › Export for the Mac*): several days of the **training diary** and their **videos**, for another MoveYears to
read. It is made for the Mac version, which is in preparation; nothing reads it back yet. This document is the
contract between the two.

| | |
|---|---|
| Written by | `MoveWell/Exchange/ExchangeWriter.swift` (what goes in: `ExchangeBuilder.swift`; the types: `ExchangeFormat.swift`) |
| Read and verified by | `Scripts/read-exchange.py` — a reference reader that shares no code with the app |
| Checked by | `Checks/linux/exchange_checks.swift` (the folder as written), `Checks/exchange-reader-check.py` (a folder written in Swift is whole for the Python reader; damaged copies are refused) |
| Status | Written by the iPhone app. **Not read by any app yet**; importing a folder, and sending anything back to the iPhone, are not designed |

The three Swift files are Foundation only and use nothing of the app but its stored models (`MoveWell/Models/`): the
Mac version can compile them as they are.

## 1. The folder

```
MoveYears 2026-11-22 to 2026-11-29/        (one day: "MoveYears 2026-11-29"; a second export of the same days: "… 2")
  manifest.json       what the folder is, and every other file in it with its size and SHA-256
  diary.json          the chosen days
  person.json         the profile                               — only if asked for
  videos/<id>.mov     the videos as recorded (.mov, .mp4 …)      — only if asked for
  analysis/<id>.…     the pose data the iPhone already had       — only if asked for
  README.txt          what this is, for whoever finds the folder
```

- A plain folder with an ASCII name: it survives AirDrop, Files, a cable or a drive. It is not zipped by the app.
- **`manifest.json` is written last**, and the folder gets its name only then (while it is being written it ends in
  `.partial`). A folder without a manifest is not complete and must not be read.
- Paths in the JSON are relative to the folder, with `/` between their parts.
- `<id>` is the video's ID (a UUID, upper case): the album's ID on the iPhone, and for a recorded exercise's segment
  also the segment's ID in its session record.

## 2. Conventions of the JSON

- UTF-8, keys sorted, pretty-printed: the same content gives the same bytes.
- **Dates** are ISO 8601 in UTC with milliseconds: `"2026-11-28T14:03:22.125Z"`. A reader accepts one to nine digits
  of fraction, or none; no other time zone. Instants are exact to the millisecond.
- **Days** are `"yyyy-MM-dd"` in the calendar and time zone of the export (`manifest.calendar`, `manifest.timeZone`).
  A video belongs to the day it was recorded, a session to the day it began, a result to its date, a stamp to the day
  it was made for.
- Numbers JSON cannot hold are the strings `"inf"`, `"-inf"` and `"nan"`, as in the app's own files.
- IDs are UUID strings; exercise and plan IDs are the library's strings.
- **Versions.** `format` is `moveyears.exchange/<major>`. A reader of version 1 refuses any other major and ignores
  keys it does not know; a writer of version 1 may add optional keys and never changes or removes one.

## 3. `manifest.json`

| Key | |
|---|---|
| `format` | `"moveyears.exchange/1"` |
| `exportID` | A UUID for this export: importing the same folder twice can be told from importing two |
| `createdAt` | When it was written |
| `app` | `name` (`"MoveYears"`), `version` (`"1.0 (12)"`), `platform` (`"iOS"`) |
| `timeZone`, `calendar` | The IANA time zone (`"America/New_York"`) and calendar (`"gregorian"`) the days were cut in |
| `days` | The days asked for, oldest first |
| `contents` | What the person chose to put in: `videos`, `analysis`, `results`, `person` (each true or false) |
| `counts` | `days`, `sessions`, `videos` (listed in the diary), `videoFiles` (in the folder), `results` (tests, questionnaires and ability entries), `stamps` (exercises marked as done and plan sessions stamped) |
| `files` | Every file of the folder but the manifest: `path`, `bytes`, `sha256` (64 lower-case hex digits), `role` (`diary`, `person`, `readme`, `video`, `analysis`) and, for a video or its pose data, `memoryID` |

A reader should check, before it trusts a folder: the format; that every listed file is there with that size and
SHA-256, and that nothing else is; that the diary has exactly these days; that what `contents` says was left out is
not there; that the counts add up. `Scripts/read-exchange.py` does exactly this and says which check failed.

## 4. `diary.json`

`format` is `"moveyears.exchange.diary/1"`. `days` holds one entry per chosen day, oldest first — also for a day on
which nothing of some kind happened (its lists are empty):

| Key | |
|---|---|
| `date` | The day |
| `stamps` | The exercises the person marked as done that day (library IDs, sorted). The iPhone keeps these for 60 days: an older day has none even if exercises were done |
| `planMarks` | Sessions of a plan the person stamped that day: `planID`, `session` (its place in the plan, from 0) |
| `sessions` | The **recorded** sessions begun that day, as the iPhone stores them (`ExerciseSessionRecord`, `MoveWell/Models/ExerciseRecord.swift`): the items, the attempts, each attempt's segments with when the exercise itself ran in the file, the plan, the events. A session followed without recording leaves no record — only its stamps |
| `videos` | The videos recorded that day, in the order they were recorded (below) |
| `checks` | Tests and questionnaires of that day, as stored (`CheckRecord`, `MoveWell/Models/Checks.swift`) — only with `contents.results` |
| `abilities` | The ability ladder's entries of that day (`AbilityEntry`) — only with `contents.results` |

A video:

| Key | |
|---|---|
| `id` | Its ID |
| `file` | Its file in the folder (`videos/<id>.mov`), or `null`: the videos were not asked for, or the file is no longer on the iPhone |
| `recordedAt`, `durationSeconds` | |
| `kind` | `exercise` (a recorded exercise's segment), `check` (a test's video — only with `contents.results`), `other` |
| `exerciseID`, `sessionID`, `planID` | For `exercise`: the library's exercise, the session record (`sessions[].id`) and the plan |
| `checkID` | For `check`: the test (`checks[].id`) |
| `analysis` | `state`: `none`, `partial` (the first pass only, about 15 frames per second), `complete`, `failed`; `estimator`: what made the pose data; `files`: the pose data in this folder (paths as in the manifest), empty without `contents.analysis` |
| `memory` | The album's entry as the iPhone stores it (`Memory`, `MoveWell/Models/Memory.swift`): the lens, the steadiness, the pinned analysis, the summaries and measures already made |

`names` gives a name to the IDs the days use, so a reader need not have the same library: `exercises` maps an
exercise ID to its name by language (`en`, `zh-Hans`, `es`); `plans` maps a plan ID to its name (the library's or the
person's own as it is now; else the name a session recorded with it). Only IDs the chosen days use are listed.

The three records "as stored" (`ExerciseSessionRecord`, `CheckRecord`, `Memory`) are the app's own models, written
with the conventions of §2. They are versioned by their own additions — every field added after the first release is
optional — and their meaning is in the source files named above. The keys in the tables are the stable layer: a
reader that needs only the days, the videos and how they hang together can ignore the stored records entirely.

## 5. `videos/` and `analysis/`

- A video is copied byte for byte (on the iPhone a copy inside one volume is a clone: it takes no time and no extra
  space until the folder leaves the phone). Its name is its ID; the extension is the stored file's, in lower case.
- `analysis/` holds, for a video that has pose data, the files that are finished and in place, under the names the
  app uses: `<id>.mgpose` (the 2D track, processed), `<id>.raw.mgpose` (as estimated), `<id>.hmr3d` (the InstantHMR 3D
  track), `<id>.hands` (hand points of the hand-movement test), `<id>.motor.json`, `<id>.review.json`. Their formats
  are the app's (`Services/PoseStore.swift`, `InstantHMR/HMRTrack.swift`, `Services/HandTrack.swift`).
- **Never copied:** a checkpoint of a pass that was stopped (`….partial`), an analysis set aside during a re-analysis,
  thumbnails, the legacy JSON of version 1.0.
- With analysis when asked (the iPhone no longer analyses a video by itself), many videos arrive with
  `analysis.state` `none`: analysing them is then the reader's to do.

## 6. `person.json`

The profile as stored (`Person`, `MoveWell/Models/Person.swift`): name, date of birth, sex, height, weight, walking
aid, and the standards chosen. Only with `contents.person`. The height and the age are what the video measures and
the comparison with guidelines need; a reader without the profile cannot make those.

## 7. What is in it, and what is not

- Only the chosen days, and of them only what was asked for. Without `results`: no test, no questionnaire, no ability
  entry, and not the tests' videos or pose data. Without `videos`: every video is still listed, with `file` `null`.
- Not in the folder: Settings, the person's own plans and routines as such (only the names of plans the days use),
  favourites, saved moments (clips marked in a video), the report for the doctor, anything of a day that was not
  chosen.
- **It is personal**: videos of a person and records about their health. The app makes it only when asked, in its own
  temporary place, sends it nowhere itself, and removes its copy when the person leaves the export page.
- Nothing in it is a diagnosis; the video estimates are experimental, as in the app.

## 8. Reading one

```bash
python3 Scripts/read-exchange.py "MoveYears 2026-11-22 to 2026-11-29"
# moveyears.exchange/1 · MoveYears 1.0 (12) (iOS) · 2026-11-29T18:02:11.000Z
# days 2026-11-22 … 2026-11-29 (8, America/New_York): 5 sessions, 31 videos (31 files), 4 results, 22 stamps
# 97 files, 2318804211 bytes
# WHOLE: every file is there with its size and SHA-256, and the diary and the manifest agree.
```

Exit status 0: whole. 1: not whole, with each reason on its own line. 2: not an exchange folder this reader reads
(no manifest, or another major version). `--json` gives the same as JSON.

In Swift, with the three files of `MoveWell/Exchange/` and the models:

```swift
let folder = URL(fileURLWithPath: "MoveYears 2026-11-22 to 2026-11-29")
let decoder = ExchangeFormat.decoder()
let manifest = try decoder.decode(ExchangeManifest.self, from: Data(contentsOf: folder.appendingPathComponent(ExchangeFormat.manifestName)))
guard ExchangeFormat.canRead(manifest.format) else { throw … }
for file in manifest.files {                                   // each file whole, before anything is used
    let (digest, bytes) = try ExchangeWriter.sha256(of: folder.appendingPathComponent(file.path))
    guard digest == file.sha256, bytes == file.bytes else { throw … }
}
let diary = try decoder.decode(ExchangeDiary.self, from: Data(contentsOf: folder.appendingPathComponent(ExchangeFormat.diaryName)))
```

## 9. Not designed yet

- **Importing** on the Mac: what becomes of a day that is already there (the `exportID` and the records' own IDs are
  what a merge would go by), and of a video the Mac analysed differently.
- **The way back**: results the Mac worked out, returning to the iPhone. Nothing in version 1 is read by the iPhone.
- A folder made **by itself** (on a schedule, over the network). Version 1 is made only when the person asks.
- Encryption of the folder. It is as private as where the person puts it.
