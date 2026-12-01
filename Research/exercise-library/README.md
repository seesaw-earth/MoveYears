# Exercise library

The Exercise tab's movements: OpenMotionLibrary v0.5 (MoveYears), 50 movement animations retargeted from
**Desk Break** (https://github.com/shlomorsh/desk-break, revision `8d475aa476b2c0e9ec6d09d8558faf17161e19ef`, MIT
License, Copyright (c) 2026 Shlomy Reshef). They are **procedural teaching prototypes: not clinically or
biomechanically validated, not a personalized prescription and not a validated clinical reference movement.**

## What ships in the app

| File | What it is |
|---|---|
| `MoveWell/Features/Exercise/Library/motions.json` | **The one editable copy of the motion data.** 50 exercises: id, name, description and cue in English, Chinese and Spanish, body area (`category`: neck, upper-body, trunk), position (`mode`: seated, standing), equipment, demo length, keyframes, review status and provenance. |
| `MoveWell/Features/Exercise/Library/exercise-library.html` | The 3D viewer. No motion data of its own: the app gives it `motions.json` as `window.__MW_LIBRARY__` before it runs, and its settings as `window.__MW_CONFIG__` (`exercise`, `tab`, `lang`, `theme`, `ts`, `lowPower`); later changes through `__mw.configure(…)`, and `__mw.setActive(false)` while it is off screen. It allows no network loads. |
| `MoveWell/Licenses/MIT-DeskBreak.txt` | Desk Break's licence, shown in Settings → Open source & licences. |

Nothing in this folder is in the app: Xcode bundles only what is under `MoveWell/`.

## In this folder

| File | What it is |
|---|---|
| `SOURCE_COMMIT.txt`, `import-report.json` | The Desk Break revision imported, and all 435 source entries: 50 converted, 385 deferred, each with the reason. |
| `LICENSE-DESK-BREAK.txt` | Desk Break's MIT License (also kept at the top of the viewer page). |
| `tools/import_desk_break_v02.py`, `upgrade_to_v04.py`, `upgrade_cartoon_v05.py` | v0.5's own development scripts (the import from a Desk Break checkout, and the viewer upgrades to v0.4 and v0.5), kept for provenance. |
| `tools/derive_app_page.py` | How the app's page was made from v0.5's `index.html`, applied once: the embedded copy of the data (identical to `motions.json`) removed; the app's settings; drawing only while something moves and never off screen; Spanish; text size; full screen and two columns in the app; no phone in the scene; Content-Security-Policy. The figure, the depth buffer, the close-ups, guides and measurements are v0.5's, unchanged. The page is now edited directly. |
| `tools/add_spanish.py` | The Spanish names, descriptions and cues added to `motions.json`. |
| `tools/carry_translations.py` | After a new import: copies the Spanish already written into the new file, by id. |
| `tools/check_library.py` | Checks `motions.json` and the page (run by `Checks/static-check.py`). |
| `tools/build_preview.py` | A browser preview with the data put in the way the app does (`preview/`, not committed). |
| `tools/check_viewer.py` | Opens the page in headless Chrome the way the app does, at iPhone and iPad sizes, and tries everything (needs Playwright). |

## Changing the library

1. Edit `motions.json` (or import again: `import_desk_break_v02.py`, then `carry_translations.py NEW.json`, then write
   the Spanish for new exercises). Keep every keyframe of an exercise with the same pose fields; phases from 0 to 1.
2. `python3 tools/check_library.py`, then `python3 tools/build_preview.py` and open the preview (add
   `?embed=1&lang=es&theme=dark&exercise=deskbreak_chin_tuck&ts=1.3` to see the in-app layout).
3. `python3 tools/check_viewer.py /tmp/shots` if Playwright is installed.

The renderer does not need to change for new exercises: it draws whatever `motions.json` holds; body area and position
only have to be one of the values above (the list groups and filters by them).

## Rules (guarded by `Checks/static-check.py`)

- One copy of the motion data; the page has none of its own.
- The Exercise tab reads no recordings or results, takes no camera or microphone, and loads no pose model; nothing in
  the checks chooses, orders or recommends an exercise.
- The animations say they are teaching prototypes: the first-time sheet, the list, under every exercise, and the
  page's own tag.
- Offline: the page loads nothing; the web view stores nothing and opens nothing but the page.
