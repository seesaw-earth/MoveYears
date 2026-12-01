# elder-assessment — Python reference for MoveWell's assessment module

The reference implementation that `MoveWell/Assessment` (Swift) is checked against. Pure Python 3, no dependencies.

- `elder/standards.py` — loads and validates `MoveWell/Assessment/Resources/standards.json` (every cut-off with its source).
- `elder/scoring.py` — SPPB (balance, gait, chair tables), FRAIL, SARC-F / SARC-CalF, World Falls Guidelines / WS/T 887
  falls stratification, AWGS 2019 and EWGSOP2 sarcopenia pathways, WHO ICOPE chair-rise screen, age-and-sex reference
  values, change against MCID / MDC.
- `elder/series.py`, `elder/measures.py` — body series from 3D (InstantHMR) or 2D (YOLO) keypoints and the video
  estimates: five and 30-second chair stands (with how far and fast the hips rise), TUG phases and the steps of its
  turn, balance holds and sway, 4 m walk (speed, cadence, step variability, arm swing), tremor frequency (Welch
  spectrum), and the Senior Fitness Test items 30 s arm curl, 2 min step and chair sit-and-reach (measured along the
  extended leg). No gravity is used: each measure estimates up from the body, so the phone's tilt does not matter.
- `elder/neuro.py` — the neurological movement tests, recorded for the doctor and never scored: arm drift (how far each
  arm sinks and the palm turns) and finger-to-nose (touches, time per touch, closest approach, the shake near the nose)
  from the body track's index fingertips and knuckles; finger tapping, opening and closing the hand and turning the
  palm from Vision hand points (count, rate, size, rhythm, hesitations, the last 10 s against the first); toe tapping
  and leg lifting; a 10-step heel-to-toe walk (steps, heel–toe gaps, distance from the line, side steps; 3D only); toe
  and heel walking (heel and forefoot heights). Arm-swing asymmetry (ASA) for the walk and the TUG is in `measures.py`.
- `elder/touch.py` — the touchscreen tests: two-target tapping (taps, hits, distance from the centre, finger-down time,
  rhythm, the same circle twice, the decline) and spiral drawing (speed, distance from the spiral, lifts, a regular
  3–12 Hz shake from a Welch spectrum of the detrended error).
- `elder/live.py` — the unattended mode's live events from the 2D pose (YOLO26n, COCO-17, about 15 frames a second):
  in place and still, seated or standing, full stands and the arms helping, back on the chair (TUG), the heel past
  the 4 m line, a step out of a balance position, knee lifts, curls, and a possible fall; `replay` runs one the
  way the app does (the live_* parity fixtures). They run the test and propose start and end; they measure nothing.
- `elder/synth.py` — synthetic stick-figure movers with known truth, seen in 3D or projected to 2D: planted feet that
  step in the TUG, seated arm curls, a march in place, and sit-and-reach trials, now with index fingers and knuckles.
- `elder/synth_neuro.py` — synthetic movers for the neurological tests: drifting arms, finger-to-nose, Vision-like hand
  points tapping, opening and turning, foot tapping and lifting, heel-to-toe, toe and heel walking, taps and spirals.

```bash
python3 tests/test_scoring.py      # against the published tables and worked examples
python3 tests/test_measures.py     # against the synthetic movers' truth (5 seeds, 3D and 2D)
python3 tests/test_neuro.py        # the neurological and touchscreen measures against their movers' truth
python3 tests/test_live.py         # the live events on 2D projections at 15 fps (front, 45°, side)
python3 tools/make_fixtures.py     # writes Tests/AssessmentKitTests/Fixtures/*.json for the Swift parity tests
```

The video measures have only been tested on synthetic movers; see `VALIDATION.md` at the top of the repository for
what they must pass before they may be used for any result.
