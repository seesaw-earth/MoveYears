# Protocol runtime — ProtocolKit

The deterministic runtime that executes a compiled protocol (`PROTOCOL_SCHEMA.md`). Plan §4, §6, §7. Code:
`MoveWell/Protocol/` (the `ProtocolKit` package target; the app compiles the same files). Foundation only; it knows
measurement IDs and result contracts, not AssessmentKit, MotorKit or any screen.

## 1. Shape

```text
adapter (screen, speech, timer, touch, store)         ProtocolKit
  event ─────────────────────────────────────────▶ ProtocolExecution.submit
                                                     ├─ ProtocolRuntime.reduce(state, event, definition)  pure
                                                     ├─ journal.append(event, state hash, effects)        durable first
                                                     └─ effects ──────────▶ adapter dispatches them
```

`ProtocolRuntime.reduce` has no clock, no random IDs, no files, no UI and no devices. Times, IDs and what a device
saw arrive inside events. Effect IDs are derived from the attempt and the revision, so replay gives the same IDs.
`ProtocolExecution` is the single serial consumer: one execution, one owner, events in order.

## 2. Identity and events

`ExecutionIdentity` = session, instance, trial, attempt (UUIDs). Envelopes add the event's ID, its producer and the
producer's own sequence (from 1), the effect it answers (`causationEffectID`), and a time on a named clock
(`ProtocolEventTime`: domain + seconds). Clocks are never assumed equal.

Events (`ProtocolEventPayload`, listed with their fields in `ProtocolLibrary/build/data-dictionary.json`):
eligibilityEvaluated, instructionsAcknowledged, setupConfirmed, attemptBegan, startRequested, acquisitionReady,
cueDelivered, touchDown, touchUp, deadlineReached, trialRecorded, artifactsCommitted, resultConfirmed,
resultCommitted, stopRequested, safetyInterruption, cleanupConfirmed.

Dispositions: **accepted** (the state advances, effects go out), **ignored** (another attempt, repeated or out of
order for its producer, late, out of turn — the formal state does not change), **rejected** (another session or
instance, a guard that failed, the attempt limit). Ignored and rejected events go to a bounded diagnostic list
(`ProtocolExecution.diagnostics`), never into the journal.

## 3. Rules no definition can change — `movewell.platform.safety@1.0.0`

- **Stop** (stopRequested, safetyInterruption) from any state that is not terminal goes to the stopping state with
  stopAcquisition then releaseResources — devices first, before anything waits for the disk. The attempt is
  invalidated: it can never become a completed result. cleanupConfirmed ends it as **canceled** (a stop) or
  **interrupted** (an interruption, a relaunch).
- **Attempts** begin only with attemptBegan, only at the attempt entry or after an attempt ended, only once the
  definition's own steps have reached the entry (eligibility, instructions, setup — a stop before them never opens a
  way around them), never for a trial already completed, and at most `attemptLimitPerTrial` times per trial.
- **Identity**: another session or instance is rejected; another attempt is ignored; each producer's events count
  once, in order.
- **Timing**: the window is locked at the cue — cue + window length, on the acquisition clock. A touch counts when it
  comes down in [cue, cue + length] by its own timestamp. After the end and before the timer: noted (lateTouches), not
  counted. After the timer: no attempt's. A touch down in the window that lifts after it keeps its real lift time; one
  still down when the hand closes does not count (heldAtEnd). A late timer ends the window, never lengthens it. A
  sample on another clock is ignored.
- **Pinned definition**: an execution runs against the definition (id, version, content hash) it started with; another
  one throws `definitionMismatch` — no silent substitution.
- **Unknown is not satisfied**: eligibility passes only when every required condition is `satisfied`.

## 4. Journal and recovery

- An accepted event is appended — with the hash of the state it leads to and the effects it asks for — **before** its
  effects are returned. If the append fails, the event is not taken and nothing goes out (`FileJournalStore`: JSON
  lines, synchronised; a torn last line is not an entry).
- `ProtocolExecution.recover` replays the journal through the reducer and checks every recorded state hash and effect
  list; a difference is a determinism failure, not something to carry on from. Replay runs no effect.
- `reconciliation()` after a relaunch, by rule: an attempt under way (a physical state, the lift window after it, or a
  physical effect pending) is **interrupted**, never resumed — no cue repeated, no device restarted; a stop under way
  is cleaned up; a result being saved is the **only** effect sent again, because saving is idempotent (its key is the
  instance). A crash while recording and a crash after the result was saved therefore end differently.

## 5. Publication and manifest

`ProtocolPublication.decide(definition, state, build)` is the one place that says what may be shown: formal only when
committed with a receipt, every trial completed, nothing invalidated and raw evidence present; shown only if the
build's policy is not hidden; scored only where the definition allows scoring, the build says scored and the protocol
is at least confirmed. The claim is never above the definition's status.

`ExecutionManifest` keeps the **planned** run (protocol reference and hash, schema and runtime versions, platform
policy, measurement and quality-gate references, instruction and source revisions, clock, cue, dependencies) apart
from the **observed** run (mode, device, OS, app, frozen area, clock, cue source, deviations). A fallback shows up as
a deviation; it is never written into the plan.

## 6. The first pilot: screenTap in shadow (Gate C)

`Features/Checks/ScreenTapPilot.swift` (`ScreenTapShadow`) and `TapSession` (`TapAttempt.swift`). Off unless a
developer sets `developer.protocolPilot.screenTapShadow` in UserDefaults, and only in Debug or research builds. The
existing screen issues every physical effect; the shadow receives the same events (the safety answers, each attempt,
Go, every touch with its timestamp, the timer, a cancel or an interruption, the save), answers its own effect requests
without doing anything, and at the save compares each hand with TapAttempt's: touches counted (down and up), late,
held. Differences are printed in Debug; nothing shown or saved depends on the shadow.

Mapping: the safety answers → eligibilityEvaluated (CheckCatalog.safetyQuestions(.screenTap), same order as the
definition's required conditions; no → satisfied, yes → not satisfied, unanswered → unknown); the setup screen's start
→ instructionsAcknowledged + setupConfirmed; *Start the test* → attemptBegan + startRequested + acquisitionReady; the
"Go!" speech starting → cueDelivered (a labelled proxy, `speechStarted`); the 30-second timer → deadlineReached; the
next hand or the save → trialRecorded; leaving the app or the area changing → safetyInterruption; *Start again* or
*Cancel* → stopRequested; the save → artifactsCommitted (SHA-256 of the trace) + resultConfirmed + resultCommitted.

Known, accepted difference: a finger still down when the next hand starts — TapAttempt waits for its lift until the
save, the protocol closes the hand when the next one begins.

Enabling the protocol to drive the screen (not just shadow it) needs: parity on physical devices (touch clock and
speech-start timing), an explicit decision on any intentional difference, and a rollback switch — plan Gate C.

## 7. Limits

- One protocol, one modality (touch). Camera tasks, composites (SPPB) and unattended workflows are Gate E.
- The journal is per execution and in memory in the pilot; a durable session store (`AssessmentSession`,
  `ProtocolInstance`, … in the album) is not built yet. Records carry `TestConditions.sessionID` (Gate A).
- The touch clock (UITouch timestamps) and ProcessInfo's systemUptime are taken to be the same clock, and the cue is
  the moment speech was reported to start: both need verifying on devices.
- No formal verification, no external protocol packs, no rule language beyond §4 of the schema.
