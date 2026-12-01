# Test guide

MoveWell's visual guidance for each test, in one file, in the style of MoveGrow's prototype: a faceless 3D figure
acts out the test in a room (chair, floor tape, wall target, counter, ruler).

**The page now ships in the app**: `MoveWell/Features/Checks/Guide/test-guide.html`, shown by
`TestGuideView.swift` from each test's page (*See how it is done*) and from the setup step of a running test (*See
how it is done*, *Show where the phone goes*). In the app it fills the screen without its header or test picker,
opens on the test and tab asked for, and follows the app's language, appearance and text size. Opened on its own in
a browser it is still the full prototype, with the picker and a language switch. The page allows no network loads
(Content-Security-Policy). Its wording follows `CheckCatalog.swift`: change both together.

- **Movement** — the protocol's steps light up as the figure does them; a timer or counter shows what is measured.
- **Setup** — what to prepare; **First check**, the conditions under which the test is skipped today (the app's
  safety questions plus the test's own); where the phone goes (with its field of view and measured distances); what
  the helper does; and *See what the phone sees*: the scene from the phone, with a check that the whole body (and
  the chair or the lines) stays in the picture for the whole test.
- **Key points** — the right way beside (or over) a common mistake, with what counts and safety notes. For the two
  record-only tests the comparison is a reference, not a mistake (grey: walking only; many small steps).

Tests: TUG, dual-task TUG, five and 30-second chair stands, 4 m walk, standing balance (one-foot standing on each
side), turn on the spot, tremor, and the Senior Fitness Test items (30 s arm curl, 2 min step, chair sit-and-reach,
back scratch), and the seven neurological movement tests (arm drift and finger-to-nose, hand movements, foot
movements, two-target tapping and spiral drawing on a phone lying flat, the 10-step heel-to-toe walk, toe and heel
walking). Chinese, English and Spanish; light and dark; text that follows the reader's size.

To try the in-app version in a browser: `test-guide.html?embed=1&test=turn180&lang=es&tab=setup&ts=1.3`
(`test` is the app's `CheckKind` raw value; `tab` is `move`, `setup` or `points`; `theme` is `light` or `dark`).

## The conservative additions (2026-11-25)

Only tests with a published protocol, low risk at home with a helper and no new cut-offs were added:

| Test | What is new | Gate before it | Result |
|---|---|---|---|
| Standing balance | One-foot standing on the left and on the right, 10 s each (not extended to 30 s) | Heel-to-toe held for 10 s | Each side recorded |
| Dual-task TUG | The TUG while naming animals | Today's ordinary TUG ≤ 15 s and steady; no walking aid | Dual-task cost (%), **recorded only** |
| Turn on the spot | 180° turn each way: steps and seconds | Stands steady unaided; no recent spinning dizziness | **Recorded only** |
| Back scratch | Senior Fitness Test item, measured with a ruler | No shoulder pain or recent shoulder surgery; stands steady unaided | Best of two trials (SFT norms) |

Left out for now (see the project's *优化建议* document): sitting-rising test (floor), Four Square Step Test
(backward steps), figure-of-8 walk and finger tapping (new algorithms needed first), 8-foot up-and-go (fast
walking; the TUG covers it), and any "motoric cognitive risk" label.

Open `test-guide.html` in a browser. The body is built from joint positions with two-link IK for the limbs; the walking
tests use the same footstep planner as `Research/elder-assessment/elder/synth.py`. Protocol wording follows
`MoveWell/Features/Checks/CheckCatalog.swift` and the Senior Fitness Test (PhenX 150202).

Two findings from the phone's view, now in the app: in portrait the phone sees only about 2.8 m of floor at 3.5 m,
so the TUG, the TUG while naming animals and the 4 m walk are filmed in **landscape**; the arm curl, step test and
sit-and-reach need the phone at the side, and the back scratch needs it behind the person.

## Aligned with the app (2026-11-25)

Brought in line with `CheckCatalog.swift` when the page moved into the app: the turn goes to the **right first**,
then back to the left, feet a little apart, and the helper taps *Turned* and counts the last step that brings the
feet together; one-foot standing is on the **right foot first**, only with someone standing by, and both feet are
tried; the video of the TUG while naming animals has **no sound**, so the helper counts the animals as they listen;
the back-scratch phone is at shoulder height, 2–3 m behind and a little to one side, with the helper on the other
side; the arm-curl helper counts aloud; the sit-and-reach has two practice tries before the two trials; the tremor
recording also starts with the safety questions; the buttons are named as the app names them (*Stop*, *In
position: start*, *Lost balance or moved feet*, *Turned*).

## The neurological movement tests (2026-11-25)

Seven opt-in tests, recorded for the doctor and never scored, each acted out with its protocol from `NeuroParts.swift`:
the arms held out with the eyes closed for 20 s then finger-to-nose with each arm; finger tapping, opening and closing
and turning the palm (hands framed alone, 60 fps); toe tapping and leg lifting while seated; tapping two circles and
tracing a spiral with the index finger on a phone lying flat on a table (no camera: *Setup* shows the phone on the
table and skips the framing check); ten heel-to-toe steps along a 3 m tape with the arms crossed, the helper walking
alongside; up to ten steps on the toes away from the phone (filmed from behind) and on the heels back towards it (from
the front). *First check* adds the question about weakness, numbness, a drooping face, trouble speaking or a change in
vision that came on suddenly, and the balance positions each walk needs first (heel-to-toe for the tandem walk,
half-step for toe and heel walking).
