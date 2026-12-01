# Third-Party Notices

MoveYears is built on **MoveGrow** (© 2026 Ziqing Shi, AGPL-3.0), whose recorder, pose pipeline, analysis queue
and review screens it keeps.

## UltralyticsYOLO

MoveYears uses the `UltralyticsYOLO` Swift package, pinned to version **8.9.15**, and the official **YOLO26l-pose** Core ML model.

- Upstream source: https://github.com/ultralytics/yolo-ios-app
- License: GNU Affero General Public License v3.0 (AGPL-3.0)
- License information: https://www.ultralytics.com/license
- Model release asset: `yolo26l-pose.mlpackage.zip`, release `v8.3.0`
- Expected SHA-256: `4e576806e5ce6cfba83ae456c7814336c0161e92b9cff59e873bf0c8b1efe777`

The model is downloaded **at build time**, verified by SHA-256, compiled by Xcode's Core ML compiler, and placed in the application bundle. The installed MoveYears app does not download the model at runtime.

MoveYears itself is released under AGPL-3.0 so that the complete application source is available under terms compatible with this dependency path. See `LICENSE`.

The unattended mode's live view uses **YOLO26n-pose** (`MoveWell/Live/Models/yolo26n-pose.mlpackage`, about 6 MB, not in
the public repository), exported from Ultralytics' `yolo26n-pose.pt` with Core ML, `nms=False`, `imgsz=640`, FP16 weights,
under the same AGPL-3.0 path; see `MODEL_PROVENANCE.md`.

## Bopstep

The unattended mode's TV screen, pointing remote, camera setup check, live YOLO decoding and multi-person tracking
(`MoveWell/Live/`) are adapted from **Bopstep** 2.7 (© 2026 Ziqing Shi), the same author's dance app.

## Desk Break · OpenMotionLibrary (the Exercise tab)

The Exercise tab's 50 movement animations (`MoveWell/Features/Exercise/Library/motions.json`) and their 3D viewer
(`exercise-library.html`) come from **OpenMotionLibrary v0.5** (MoveYears; the viewer carries MoveYears's AGPL-3.0
notice, © 2026 Ziqing Shi). Its motion data was retargeted from **Desk Break**:

- Upstream: https://github.com/shlomorsh/desk-break, revision `8d475aa476b2c0e9ec6d09d8558faf17161e19ef`
  (`Research/exercise-library/SOURCE_COMMIT.txt`; `import-report.json` lists all 435 source entries, 50 converted,
  385 deferred, each with the reason).
- License: **MIT License**, Copyright (c) 2026 Shlomy Reshef (parametric.co.il). The full notice stays at the top of
  the viewer page, in `Research/exercise-library/LICENSE-DESK-BREAK.txt` and in the app
  (`MoveWell/Licenses/MIT-DeskBreak.txt`, Settings → Open source & licences).
- Every exercise in `motions.json` records its source id and category, the revision, the licence, the author and the
  conversion method. MoveYears added the Spanish names, descriptions and cues.
- The animations are procedural teaching prototypes: not clinically or biomechanically validated, and not a
  prescription or a validated clinical reference movement.

## InstantHMR

`MoveWell/InstantHMR/` re-implements in Swift the inference steps of InstantHMR (crop, CLIFF vector, kinematic-fit
inputs; https://github.com/Naturalpad-studio/InstantHMR, Apache-2.0). The InstantHMR and MHR Core ML models are
**not** part of this repository (`*.mlpackage` is ignored); they are compiled into the app at build time from a
local folder (see `INSTANTHMR.md`). Only the Medium network is shipped.

- InstantHMR model weights: Meta **SAM License** (Nov 19, 2025). The full text is bundled in the app
  (`MoveWell/Licenses/SAM-License.txt`, Settings → Open source & licences), as the licence requires. The App
  Store build is to use the `medium_commercial` checkpoint (recorded in `MODEL_PROVENANCE.md`); the other
  checkpoints are non-commercial only.
- MHR (Momentum Human Rig), https://github.com/facebookresearch/MHR: Copyright (c) Meta Platforms, Inc. and
  affiliates, **Apache License 2.0** (`MoveWell/Licenses/Apache-2.0.txt`).

## Clinical instruments and standards (MoveYears)

MoveYears implements published test protocols, questionnaires and cut-offs. No copyrighted text is reproduced beyond
short item wording; each is cited in `MoveWell/Assessment/Resources/standards.json` and in the app.

- **CDC STEADI** (Timed Up and Go, 30-Second Chair Stand, 4-Stage Balance Test, gait observation checklist): U.S.
  Centers for Disease Control and Prevention; U.S. government works, public domain. Use does not imply CDC endorsement.
- **Short Physical Performance Battery** (Guralnik et al., J Gerontol 1994): scoring tables as published; the
  protocol is freely used in research and clinical practice.
- **World Falls Guidelines 2022** (Montero-Odasso et al., Age Ageing 2022) and **WS/T 887—2026, WS/T 888—2026**
  (National Health Commission of the People's Republic of China): stratification algorithms and cut-offs as
  published, cited, not reproduced.
- **EWGSOP2** (Cruz-Jentoft et al., Age Ageing 2019), **AWGS 2019** (Chen et al., J Am Med Dir Assoc 2020), **WHO
  ICOPE** (locomotor capacity module): cut-offs as published.
- **FRAIL scale** (Morley, Malmstrom, Miller, J Nutr Health Aging 2012) and **SARC-F** (Malmstrom & Morley; SARC-CalF,
  Barbosa-Silva et al.): free to use with citation. The Chinese and Spanish wordings in the app are MoveYears's own;
  for clinical or research use, substitute the published validated translations (`VALIDATION.md`).
- **LOINC** codes (e.g. 89423-8): © Regenstrief Institute, Inc., used under the LOINC licence (https://loinc.org/license/).
