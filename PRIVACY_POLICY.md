# MoveYears Privacy Policy

**Effective date: November 29, 2026**

MoveYears · 常动 (until November 2026 developed under the working name MoveWell) is an iPhone app that plays movement exercises to follow, guides the standard movement tests used with older adults (Timed Up and Go, chair stands, standing balance, a 4-metre walk, a tremor recording, and optional neurological movement tests), records the answers to screening questionnaires (falls questions, FRAIL, SARC-F), and keeps the results and videos privately on the user's iPhone.

## Data processing

MoveYears does not require an account. The profile (name or nickname, date of birth, sex, height, usual walking aid), recorded or imported videos, pose and hand keypoints, finger traces from the touchscreen tests, test results, questionnaire answers (including falls, health conditions and weight loss), the ability checklist and notes are processed and stored locally on the device, in the app's protected storage.

Some of this is health information. MoveYears does not operate a backend for it and does not transmit it to the developer or to anyone else. Nothing is uploaded automatically.

## Camera, motion sensors and Photos

The camera is used only when the user chooses to record a test or a video, to show the user beside the figure in Follow Along (on unless turned off; nothing is recorded), or, if turned on, a recorded exercise session (below). While the camera is open, MoveYears reads the phone's motion sensors to tell whether the phone is being held still; a short summary is stored with the recording on the device. The system Photos picker is used when the user chooses a video from the photo library; a private local copy is made for analysis and the original Photos item is not modified. MoveYears never reads the photo library. If the user taps Save to Photos, MoveYears asks for add-only access, which lets it add an exported video or image but not read the library.

## Spoken instructions

Instructions are spoken with the iPhone's built-in speech voices, on the device. The videos of the tests have no sound track: for the neurological tests the moments at which the app spoke each instruction, its start cue and its end are kept with the result, as times, so that the video's time can be labelled; nothing that was said or heard is recorded. In Follow Along the coaching cues (how a movement goes, a reminder now and then) are the same for everyone and are spoken whatever the person does: they are not based on the camera's picture. MoveYears uses the microphone only in the on-your-own mode on a TV, and only if allowed, to hear its own start beep; nothing is recorded (see below).

## Siri, Spotlight and Shortcuts

MoveYears offers seven shortcuts that Siri, Spotlight and the Shortcuts app can run, for example "Start my exercise in MoveYears" or "When to get help in MoveYears". Each one only opens a page of the app: today's exercise, the exercise library, one of five named tests, one of three named guided checks, the trends, the report for the doctor, or when to get help. MoveYears is told only which page was asked for. It sends nothing to Siri: no result, no video, no profile detail, and none of the names you gave your own routines or plans — the shortcuts name only fixed pages of the app. Nothing starts by itself: the page opens and the person starts.

What a person says to Siri is handled by Apple under Apple's own privacy terms, not by MoveYears. Apple states that it may extract anonymised App Shortcuts data — the phrases, titles and descriptions built into the app, which are the same for everyone — to improve the experience.

## Notifications

If the user turns them on, MoveYears shows local notifications on this iPhone when videos have been analysed in the background, or when iOS paused the analysis. They are created on the device, never contain a result, and nothing is sent to a server; MoveYears does not use remote (push) notifications. They can be turned off in MoveYears or in the iPhone's Settings.

## Video estimates

MoveYears estimates some test values from the video on the device (for example, the time of five chair stands or walking speed). These estimates are experimental: they are shown next to the result measured the standard way and are not used for any risk level or score. They are stored with the other analysis data on the device.

## Neurological movement tests

The neurological movement tests are off until the user turns them on in the profile. For the hand movements, MoveYears finds 21 points on each hand in the video with Apple’s Vision framework, on the device, and stores them with the other pose data. The two touchscreen tests (two-target tapping and spiral drawing) use no camera: MoveYears records where and when the finger touched the screen during the test, the hand used and the hand the person writes with, and keeps this on the device with the result. These tests are recorded for the doctor and never scored; like the rest of the data, they leave the device only in a report or export the user chooses to share.

## Doing the tests on your own, on a TV

In this optional mode the phone stands on a stand and a TV shows the instructions. While a session runs, MoveYears reads the person’s pose from the camera on the device about 15 times a second (YOLO26n-Pose) to run the tests: to notice when they are in place, count, say Stop and notice a possible fall. These live points are not stored; each test’s video is recorded and analysed on the device like any other.

If the person allows the microphone, MoveYears listens during the session for its own start beep, only to note when it was heard. The sound is checked a few milliseconds at a time for the beep’s pitch and dropped at once: nothing is recorded or kept, and the videos have no sound track. Without the microphone, the mode still works.

The TV shows the picture from the camera while the person sets up. With AirPlay Screen Mirroring this picture travels over the home network to the TV, as any mirrored screen does; with a cable it does not leave the cable. Nothing is sent anywhere else.

## Exercise

The Exercise tab plays animations of movements, also in Follow Along (a guided session), and measures nothing. In Follow
Along, *Show me beside the figure* (on unless turned off, in the setup or on the session's screen) shows the person
with the front camera beside the animation while the session is on the phone's own screen, with their skeleton drawn
over the picture by a pose model on the device (YOLO26n-Pose). The picture and the points are only shown: nothing is
recorded, stored, compared, scored or sent. If the phone's screen is mirrored to a TV with AirPlay, the picture
travels over the home network to the TV, as any mirrored screen does. The microphone is not used. The exercises you star, your routines (lists of exercises with
how to play them), which routine is shown first and which one you followed last, your weekly plans (a sample plan you
chose or a plan of your own: lists of exercises for each session of a week) with the sessions and the days you mark as
done, are stored on the device, apart from your recordings and results; they are not part of the report for the doctor. They are part of the export for the Mac when you make one (below). The Exercise tab can be used without a profile.

**Recorded exercise (experimental).** Off unless the user turns on *Recorded exercise* in Settings, and then chosen
in each Follow Along setup (*Film me while I follow*). In that session the camera films the person during each
exercise, from the start countdown before it (in a session that keeps going by itself, from a few seconds before the
rest ends) — not during the rest of a rest or while choosing — and the videos are stored on the device with the other
recordings, with a record of the session (the exercises, when each was filmed, how its demonstrations were timed, and the weekly plan it was a session of, if any). A
video in which no exercise began is deleted at once. When the user asks for it (for a day's videos or for one
video; or after the session, if automatic analysis is turned on in Settings) each video is analysed on the device
with InstantHMR to describe the movement and to estimate how far the person moved in that exercise (for example the
angle of a head turn), for each demonstration and day by day; these are experimental video estimates, compared with
no norm, not scored and not added to the report for the doctor. While the session
runs, MoveYears reads the person's pose from the camera about 15 times a second (YOLO26n-Pose) so that they can choose
with a hand on the TV and so that it notices when they step out of view; these live points are not stored. The hand
the person chooses with, how long they hold on a choice and whether they did the short practice are kept with the
app's settings. The
microphone is not used and the videos have no sound. The TV (or the phone on its stand) shows the camera's
picture while the person gets into place and beside the animation during the session (with AirPlay Screen Mirroring
this picture travels over the home network to the TV), with the instructions and that the camera is on or recording. Nothing is sent anywhere else.

## Report for the doctor and other exports

The report for the doctor (PDF, a FHIR file for electronic health records, and a CSV table), exported videos and images, and pose or result files are made on the device and leave it only when the user chooses where to send them with the iOS share sheet. The user can leave the name out of the report.

*Export for the Mac* makes one folder from the days the user chooses: the exercises marked as done and the plan sessions stamped on those days, the records of recorded exercise sessions, the videos of those days and — each only if the user leaves it switched on — the movement data already worked out from them, the tests and questionnaires of those days, and the profile. The folder is made on the device, in the app's temporary storage, and is not sent anywhere by MoveYears: the user sends it with the iOS share sheet (for example AirDrop to their own Mac) or saves it with Files, or does neither. MoveYears removes its copy of the folder when the user leaves the export page. The folder is not encrypted; it is as private as the place the user puts it.

## Analytics, advertising and tracking

MoveYears contains no advertising, no third-party analytics and no cross-app tracking. It marks the duration of some of its own steps (for example loading a model or analysing a video) with Apple’s performance markers; these hold no personal information, are not stored by MoveYears and are seen only by a developer profiling a connected device with Apple’s tools.

## Local storage

Recordings, pose data, the profile and results are stored in MoveYears’s data folder on the device, which is excluded from automatic backup. While a video is analysed again, its earlier analysis is kept in the same folder until the new one is saved. Settings, starred exercises, routines, weekly plans and the days and sessions marked as done are stored with the app’s settings and, like other app settings, are part of the device’s backups. Deleting MoveYears or losing the device may remove the stored recordings and results. Export anything you want to keep before deleting the app or changing phones.

## Medical information

MoveYears guides standard tests and compares the results with published guidelines. It does not diagnose, is not a medical device and does not replace a doctor or physiotherapist. In an emergency, call your local emergency number.

## Open source

MoveYears is open-source software under the GNU Affero General Public License v3.0 and is built on MoveGrow. It uses open-source components, including UltralyticsYOLO (AGPL-3.0). Source code and notices: https://github.com/seesaw-earth/MoveYears

## Support and privacy questions

Use https://seesaw-earth.github.io/MoveYears/support.html. Please do not post health information, videos or other personal details in a public GitHub issue.

The developer and App Store seller is **Ziqing Shi**.
