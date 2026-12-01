# MoveYears 1.0 — App Store submission checklist (new app)

MoveYears is published as a **new app**, separate from MoveGrow: its own bundle ID, App Store record, repository,
privacy and support pages. Store text, review notes and the privacy answer are in `APP_STORE_METADATA.md`.

## Identity

- App Store name: **MoveYears: Movement & Mobility** (常动：运动与身体能力 in Chinese; `APP_STORE_METADATA.md`) · Home
  Screen name: **MoveYears** (常动 on an iPhone set to Chinese)
- In Xcode the project, the target, the scheme and the app bundle are still called **MoveWell** (`MoveWell.xcodeproj`,
  `MoveWell.app`, archives named "MoveWell …"). Nothing a person reads is: the name on the Home Screen, in Settings,
  in the permission alerts and for Siri comes from `CFBundleDisplayName` and `InfoPlist.xcstrings`.
- Version **1.0**, build **2** (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`, the same in both build configurations;
  raise the build for every upload — App Store Connect takes each number once)
- Bundle ID: **com.ziqingshi.moveyears** (`com.ziqingshi.movewell` until 2026-11-29; changed before the first
  upload, because **it cannot be changed after a build is uploaded**). The background tasks are named under it, as a
  continued task's name has to be: `com.ziqingshi.moveyears.analysis` and `com.ziqingshi.moveyears.continued.*`
  (`MoveWell/Info.plist`, `Services/BackgroundWork.swift`). `Checks/static-check.py` names the identifier once and
  holds the project, `Info.plist` and the code to it.
- To the phone this is another app than a build made before the change: such a build stays installed beside the new
  one, with its own videos and results, until it is deleted. Nothing is carried over.
- The Mac app's identifier is the Mac project's own (`Scripts/generate-mac-project.py`); see *The Mac app* below.
- Seller / copyright: **Ziqing Shi**, © 2026
- Primary category: Health & Fitness · primary language English (U.S.) · localisations zh-Hans, es

## Before creating the App Store record

1. Register `com.ziqingshi.moveyears` under Certificates, Identifiers & Profiles (App ID; no extra capabilities
   beyond Background Modes → Background processing). With automatic signing Xcode registers it at the first build.
   If an App Store Connect record was already made for `com.ziqingshi.movewell`: as long as no build was uploaded
   under it, its bundle ID can still be set to the new one (App Information). If one was, that record keeps the old
   identifier for good, and the app needs a new record.
2. In Xcode, choose the team for the **MoveWell** target (the scheme is *MoveWell* too; the app it builds is shown
   as MoveYears).
3. Create the app in App Store Connect with that bundle ID and SKU `MOVEWELL-IOS-001`.

## Source release (AGPL-3.0)

1. Create the public repository **`seesaw-earth/MoveYears`** and push this tree (`Scripts/publish-github.sh`;
   see `PUBLISH_GITHUB.md`). The clone may still point `origin` at MoveGrow's repository; the script refuses
   to push there.
2. Enable GitHub Pages from `/docs`: privacy `https://seesaw-earth.github.io/MoveYears/privacy.html`, support
   `…/support.html`, home `…/`. These are the URLs the app's Settings open.
3. Tag the exact archived build (`v1.0.0`) only when the public source matches it.
4. Read `LICENSE_COMPATIBILITY_NOTE.md` (AGPL in the App Store; InstantHMR weights under the SAM License) and
   set the custom EULA in App Store Connect if you stay on the AGPL path.

## Models

- **YOLO26l-pose**: `Scripts/bundle-yolo-pose.sh` downloads the pinned Ultralytics asset at build time, checks
  its SHA-256 and compiles it into the app (first clean build needs internet; then a cache is used).
- **InstantHMR (Medium only)**: keep `InstantHMRMediumNet` (converted from the **`medium_commercial`**
  checkpoint), `InstantHMRFit2`, `InstantHMRFit1` (optional) and `MHRBodyKeypoints` in `~/Downloads/coreml`;
  clear quarantine (`xattr -dr com.apple.quarantine ~/Downloads/coreml`); copy the build log's
  `weight.bin SHA-256` line into `MODEL_PROVENANCE.md`. See `INSTANTHMR.md`.

## Before every upload

```sh
python3 Scripts/appstore-preflight.py source     # once per unzipped copy of the tree, before building
#   then Product > Clean Build Folder, and Product > Archive (scheme MoveWell, Any iOS Device)
python3 Scripts/appstore-preflight.py archive    # the newest archive; or give the .xcarchive
#   then Organizer > Validate App, and Distribute App
```

`source` removes the download quarantine from the tree and from the model folder, and looks at the icon and at
what the app's folder would carry into the app. `archive` changes nothing: it reads the app inside the archive, which
is what is uploaded. Each line it prints is one thing; it ends with *Nothing found.* or a count.

What App Store Connect sends back by e-mail after an upload, and what stands in its way here:

| The e-mail | What it is | What stands in its way |
|---|---|---|
| ITMS-91109 | a file with `com.apple.quarantine` (refused in **macOS** apps since February 2025; it arrives with anything unzipped from a browser download, and a build copies it: Core ML weights, `.json`, `.strings`, PNGs) | iPhone app: `bundle-instanthmr.sh` removes it from each model and the last build phase, *Strip Quarantine Attributes*, removes it from the whole app and stops the build if any is left. **Mac app: `MoveWellMac.xcodeproj` has no script phase**, so there the `source` step and a clean build are what remove it, and the `archive` step is what shows it is gone. |
| ITMS-90683 | a kind of protected data the code refers to, with no purpose text | three texts (camera, microphone, adding to Photos) in three languages; `Checks/appstore-preflight-check.py` compares them with the names the sources use, the `archive` step with the built code (the package's code included) |
| ITMS-91053 | a "required reason" API with no reason in the privacy manifest | `PrivacyInfo.xcprivacy` gives four (UserDefaults, file dates, free space, the uptime clock); compared in the same two places. Not required of a Mac app. |
| ITMS-90717 | an icon with an alpha channel | the `source` step reads the PNG |
| ITMS-90725 | built with an SDK that is too old | since 28 April 2026: the iOS 26 SDK or later, from a released Xcode (a beta cannot upload); the `archive` step reads which SDK built the app |
| "Missing Compliance" | no answer about encryption | `ITSAppUsesNonExemptEncryption` = NO in the app (it hashes files; it encrypts nothing itself) |
| a version or build already used | — | raise `CURRENT_PROJECT_VERSION` for every upload (both configurations; `Checks/static-check.py` holds them to one number) |
| ITMS-90474 | an iPad app that does not turn all four ways | the app is for iPhone only (`TARGETED_DEVICE_FAMILY = 1`) |
| ITMS-90242, ITMS-90296 | a Mac app with no category, or not sandboxed | the `archive` step reads both in the Mac app |

The script was written and checked where there is no Xcode: `python3 Checks/appstore-preflight-check.py` builds
stand-in apps, damages them one way at a time and expects each to be refused for that reason, with a stand-in for the
attribute. **Run that check once on the Mac**: there it sets and removes the real `com.apple.quarantine`. The
signature, the architectures and the Mac app's sandbox are read only on a Mac, and have not been.

In an archive of the iPhone app, expect these models: InstantHMRMediumNet, InstantHMRFit2, (InstantHMRFit1),
MHRBodyKeypoints, yolo26l-pose, yolo26n-pose.

## Before TestFlight

- First build: fix any compile errors (the tree was prepared without a Swift compiler; see `VALIDATION.md`),
  then `swift test`, `bash Checks/linux/run.sh`, `bash Checks/check-on-mac.sh`.
- On a clean iPhone, in Airplane Mode:
  - welcome pages → profile → Checks tab;
  - Falls risk check end to end (questions → FRAIL → two 4 m walks with the helper's timer);
  - every single test with and without the camera, in helper mode and alone mode; the safety questions stop a test;
  - "Ready… Go!" heard with the ring/silent switch on silent;
  - a cancelled test leaves no recording behind;
  - results: source chips open, change since last time, video estimate shown apart and labelled experimental;
  - Report for the doctor: PDF pages on A4, FHIR and CSV files open, name on/off;
  - When to get help; Settings links (privacy, support, source);
  - largest Dynamic Type size and VoiceOver on the Checks tab, a test run and a result;
  - relaunch: data kept; delete app: data gone.
- Real people: try each test's suggested phone position with an older adult and a helper.

## Before App Review

- Screenshots: Checks home, a test with the timer, a result with its sources, the report — no diagnostic claims.
- Age-rating questionnaire: medical/treatment information — infrequent/mild.
- App Privacy: "Data not collected" (re-verify against the archived build).
- Questionnaire wording: replace the Chinese and Spanish FRAIL / SARC-F texts with the validated translations,
  or note in the review notes that the app's own renderings are shown (`VALIDATION.md`).
- Review notes: use the text in `APP_STORE_METADATA.md` (standard method first; video estimates never scored;
  guideline 1.4.1).

## The Mac app

`MoveWellMac.xcodeproj` is written by `Scripts/generate-mac-project.py`, which names its identifier
(`BUNDLE_ID`, `com.ziqingshi.movewell.mac` when it was written), and `MoveWellMac/Mac/MacPlatform.swift` and
`MoveWellMac/Info.plist` name the archive's type (`com.ziqingshi.movewell.archive`). Neither has been uploaded or
released. To give them the new name, in a tree that has the Mac app:

```sh
grep -rlI 'com\.ziqingshi\.movewell' Scripts/generate-mac-project.py Checks/mac-project-check.py MAC.md MoveWellMac MoveWellMac.xcodeproj \
  | xargs sed -i '' 's/com\.ziqingshi\.movewell/com.ziqingshi.moveyears/g'
python3 Scripts/generate-mac-project.py && python3 Checks/mac-project-check.py
```

A Mac app sold as one purchase with the iPhone app (one App Store record for both) would have to carry the iPhone
app's identifier itself, not `….mac`: decide that before the Mac app's first upload.

## Open on 2026-11-29

- The repository and its pages are not published: `https://seesaw-earth.github.io/MoveYears/privacy.html` and
  `…/support.html` answered with an error (so did the addresses under the working name). App Store Connect asks for
  both, the app's Settings open them, and App Review opens them: publish first (*Source release* above;
  `Scripts/publish-github.sh` has not been run where this was written — it needs GitHub's `gh` and an account).
- The last Xcode build this tree records is the Debug build of 2026-11-26 (`VALIDATION.md`). What was added since —
  the name, the colours and Siri; analysis when asked and the export; the code moved for the Mac app — was prepared
  without Xcode. The first archive will say what does not compile; nothing is ready to upload before it does.

## Still outside this ZIP

The public repository and Pages, the App Store Connect record, screenshots, age rating, pricing and availability,
signing, TestFlight upload and submission.
