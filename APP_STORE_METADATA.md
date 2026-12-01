# MoveYears · 常动 1.0 — App Store metadata draft (new app)

The product is **MoveYears · 常动**, a personal movement intelligence platform (named on 2026-11-29; `MoveWell` was the
working name and remains the Xcode project and target).

## App information

- **Platform:** iOS 17+
- **Name:** MoveYears: Movement & Mobility (English, 30 characters) · 常动：运动与身体能力 (Chinese, Simplified) · MoveYears: Movimiento (Spanish, 21; the limit is 30)
- **Home-screen display name:** MoveYears · 常动 on an iPhone set to Chinese (`InfoPlist.xcstrings`). Siri answers to these and to “Move Years” and “Changdong” (`INAlternativeAppNames`).
- **Primary language:** English (U.S.); localisations: Chinese (Simplified), Spanish
- **Bundle ID:** `com.ziqingshi.moveyears` (a new app, separate from MoveGrow; `…movewell` until 2026-11-29)
- **SKU:** `MOVEWELL-IOS-001`
- **Version:** 1.0 · **Build:** 2 (raise it for every upload)
- **Primary category:** Health & Fitness
- **Secondary category:** Medical — only if a reviewer-facing justification is ready; otherwise none
- **Copyright:** © 2026 Ziqing Shi
- **Price:** Free
- **Age rating:** 4+ (no objectionable content); medical/treatment information: *infrequent/mild* (general health information)

## Public URLs

- **Privacy Policy URL:** `https://seesaw-earth.github.io/MoveYears/privacy.html`
- **Support URL:** `https://seesaw-earth.github.io/MoveYears/support.html`
- **Marketing URL:** `https://seesaw-earth.github.io/MoveYears/`
- **Source Code:** `https://github.com/seesaw-earth/MoveYears`

## Subtitle (30)

**Understand how you move** (English, 23) · **了解自己的运动能力** (Chinese) · **Entienda cómo se mueve** (Spanish)

## Promotional text (156 of 170)

Understand how you move. Keep doing what you love. Exercises to follow with a 3D figure, the movement tests clinics use, and your own record over the years.

## Description (2,996 of 4,000)

MoveYears · 常动 is a personal movement intelligence platform: it helps you understand how you move, and how that changes over the years, so you can keep doing what you love.

Three parts, each with its own colour and symbol
• Exercise — fifty movements to follow with a 3D figure, seated or standing; weekly plans, your own routines, a stamp on each day you moved
• Checks — the standard movement tests that doctors and physiotherapists use with older adults, guided step by step, compared with published guidelines
• Records — your videos and results over time, and a clear report for your doctor

Tests, step by step, with spoken instructions
• Timed Up and Go
• Five chair stands and the 30-second chair stand
• Four-stage standing balance
• 4-metre walking speed
• A short tremor recording for the doctor
• Optional neurological movement tests for the doctor — arms held out and finger-to-nose, quick hand and foot movements, tapping and spiral drawing on the screen, heel-to-toe and toe and heel walking — recorded, never scored
• Falls questions (World Falls Guidelines), FRAIL and SARC-F questionnaires, grip and calf measurements

Three check-ups
• Falls risk check — three questions, then a walking test if needed
• Strength and mobility — the Short Physical Performance Battery (0–12)
• Muscle health — the sarcopenia screening pathway (AWGS 2019 in Asia, EWGSOP2 elsewhere)

Made for every adult — and readable for older eyes
• Colours chosen and measured for colour-blind readers; every colour comes with a symbol and a name
• Safety questions before every test, and a helper standing by
• A large timer for the helper, as clinics use a stopwatch
• "Ready… Go!" spoken aloud, even on silent
• Large text and buttons; English, 简体中文 and Español
• Twelve everyday abilities, from stairs to dressing, to notice changes early

Clear, honest results
• Every result shows the guideline it is compared with and its source
• Changes are judged against each test's measurement error
• A report for the doctor as PDF, FHIR (electronic records) and CSV
• "When to get help": emergency signs and what to do after a fall

Your videos, when you ask
• Record a test or an exercise session on video and keep it with its result
• MoveYears analyses a video on your iPhone when you ask — one video, or a whole day's at once
• Export the days you choose, diary and videos, as a folder to keep on your own computer

By voice
• "Start my exercise in MoveYears" — seven Siri shortcuts open a part of the app; nothing starts until you start it

Private and open
• No account; videos and results stay on your iPhone
• No advertising, analytics or tracking
• Open source (AGPL-3.0)

What MoveYears estimates from a video is experimental: it is shown beside the result measured the standard way, for comparison only, and is never used for a result, a score or a risk level.

MoveYears does not diagnose, is not a medical device and does not replace your doctor. In an emergency, call your local emergency number.

## Keywords (100 of 100)

balance,exercise,falls,TUG,chair stand,SPPB,sarcopenia,frailty,gait,walk,physio,senior,elderly,rehab

None repeats a word of the name (*movement*, *mobility*): the store searches the name as well.

## Review notes (3,805 of 4,000)

MoveYears is a local tool: movement exercises to follow, and the standard movement tests used with older adults. No account or login. Nothing is sent anywhere.

Core flow for review
1. First launch: read the welcome pages, then create a profile with any name and a birth date (e.g. 1950).
2. Checks > Falls risk check: answer the three questions ("Yes" to feeling unsteady leads to the FRAIL questions and then the 4-metre walk, as the World Falls Guidelines algorithm does).
3. Answer the five safety questions ("No" to each), choose "With family or a friend", then open the camera or tap "Do the test without video". Tap "Start the test"; "Ready… Go!" is spoken; tap "Stop" after a few seconds; save.
4. The result shows the time, the guideline cut-offs with their sources, and the falls risk level. Checks > Report for the doctor prepares PDF, FHIR and CSV files for the share sheet.
5. Exercise: choose a movement and follow the 3D figure.
6. Settings > When to get help lists emergency signs; it is the same for everyone and never depends on a result.

Health measurements (guideline 1.4.1)
- Every value used for a result is measured the standard way by the user or a helper (a timer, a count, a confirmed 10-second hold), as the published protocols do with a stopwatch (CDC STEADI, SPPB). The app compares these values with published cut-offs and shows the source of each (Settings > About the results; each result's source chips).
- The app can also estimate values from a recorded video with an on-device pose model. These estimates are labelled experimental, shown beside the standard value, and never used for any result, score or risk level.
- The app does not diagnose and says so on the welcome pages, in Settings and in each report.

Video analysis and background processing
- A video is analysed only when the person asks: Records > "Videos to analyse" > Analyse (a day's videos), or Analyse on a video's own page. Settings > Analysis has a switch to analyse new videos automatically; it is off by default.
- Background Modes > Background processing is used only to finish an analysis the person started (BGContinuedProcessingTask on iOS 26 and later, with the system's progress display; BGProcessingTask otherwise). Nothing else runs in the background.
- The pose models are compiled into the app; nothing is downloaded at runtime.

Export
- Records > Trends > "Export for the Mac" (also Settings > On this device) writes the chosen days as a plain folder (JSON files and the videos) and hands it to the share sheet or to Files. It is for the person's own computer; no companion app is needed to read it, and the app sends nothing itself.

Siri and Shortcuts (App Intents; Settings > Siri lists the phrases)
- "Start my exercise in MoveYears", "Start the Timed Up and Go test in MoveYears", "When to get help in MoveYears". Each shortcut only brings the app to the front on a page; none starts a test, a recording or a session, and none runs while a test or a sheet is open (Siri then says so). No data is donated to Siri.

Privacy and permissions
- Profile, videos, pose data, results and questionnaire answers are stored on the device and not transmitted. Export happens only through the share sheet or Files.
- Camera: recording tests and videos for the doctor, and showing the person beside the exercise figure.
- Microphone: only in the optional on-your-own mode, to hear the app's own start beep; the sound is checked and dropped at once, never recorded or sent.
- Photo library: add-only permission for "Save to Photos"; imports use the system picker; the library is never read.
- Motion sensors are read while the camera is open to tell whether the phone is held still; no prompt is involved.

Open source: AGPL-3.0; source and notices at https://github.com/seesaw-earth/MoveYears

## The form's other fields (version page)

- Support URL and Marketing URL: under *Public URLs* above. Copyright: `2026 Ziqing Shi`. Sign-in required: no.
- Version release: by hand after approval, for a first release.
- China mainland (App Compliance, since 2026-11-16): two declarations, AI-generated or synthetic content services
  and features that need a Security Assessment. The app has none of Apple's examples (chatbots, image or video
  generation, voice or face alteration; end-to-end encrypted messaging). An ICP filing number is asked of "some
  apps"; whether this one needs it under Chinese rules is the developer's to settle, or China mainland is left out
  of the availability for now.

## App Privacy

If the archived binary contains no telemetry or third-party data collection beyond the audited code: **No, we do not collect data from this app.** Re-verify against the final build and every SDK before publishing the label.
