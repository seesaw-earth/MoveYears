// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The exercise screen's projection (Features/Exercise/ExerciseStagePresentation.swift, ExerciseStageMapper.swift;
// UX roadmap 3.2, regression matrix "Session" and "Pose"): one screen made from the engines' own state, with the
// actions as descriptors that carry the state and the revision they were shown for.
import Foundation

extension UXHarness {
    @MainActor static func stage() {
        let lib = exercises()
        let seated = lib.first { $0.position == .seated }!
        let standing = lib.first { $0.position == .standing }!
        let ex = [seated, standing, seated]
        let items = [FollowAlongItem(exerciseID: ex[0].id, cycleSeconds: 2, cycles: 2, restSeconds: 10),
                     FollowAlongItem(exerciseID: ex[1].id, cycleSeconds: 2, cycles: 1, restSeconds: 0),
                     FollowAlongItem(exerciseID: ex[2].id, cycleSeconds: 2, cycles: 1, restSeconds: 0)]
        var e = FollowAlongEngine(items: items)
        func view(_ t: Double) -> ExerciseStagePresentation { ExerciseStage.follow(e, exercises: ex, now: t) }
        func ids(_ p: ExerciseStagePresentation) -> [String] { p.actions.map(\.id) }

        check(view(0).phase == .setup && view(0).actions.isEmpty, "before Begin: the setup, no actions")
        _ = e.begin(now: 0)
        var p = view(0)
        check(p.phase == .ready && p.instruction == .getReady(.seated, recorded: false) && ids(p) == ["follow.start", "follow.skip"]
              && p.actions[0].emphasis == .primary, "Get ready: where to sit or stand, Begin first")
        check(p.actions.allSatisfy { if case .follow(_, let shown, let r) = $0.token { return shown == e.state && r == e.stateRevision } else { return false } },
              "every action carries the state and the revision it was shown for")
        let readyRevision = e.stateRevision
        _ = e.perform(.start, shown: e.state, revision: readyRevision, now: 1)
        p = view(1.5)
        check(p.phase == .moving && p.demonstration == 1 && p.demonstrations == 2 && ids(p) == ["follow.pause", "follow.skip"],
              "moving: demonstration 1 of 2 (a teaching loop, not a repetition), Pause and Skip")
        check(view(1.5) == view(2.5), "the projection does not change inside a demonstration (the screen does not redraw 4× a second)")
        check(view(3.5).demonstration == 2, "…and does at the next demonstration")
        _ = e.tick(now: 5.1)
        p = view(5.1)
        check(p.phase == .resting && p.currentExerciseID == ex[0].id && p.shownExerciseID == ex[1].id && p.nextExerciseID == ex[1].id
              && p.showsRestClock, "rest: the figure shows the NEXT exercise, which is not one that was done")
        check(ids(p) == ["follow.next", "follow.extendRest", "follow.pause"], "rest: Next, +30 s, Pause")
        _ = e.tick(now: 15.2)
        p = view(15.2)
        check(p.phase == .ready && p.instruction == .getReady(.standing, recorded: false),
              "a rest that runs out ends in Get ready for the next exercise, never in movement")
        _ = e.perform(.start, shown: e.state, revision: e.stateRevision, now: 16)
        _ = e.tick(now: 18.1)
        check(view(18.1).phase == .ready && view(18.1).instruction == .getReady(.seated, recorded: false),
              "no rest set (0 s): the next exercise's position is still presented before Begin")

        // Stale presses: the same state visited twice.
        var f = FollowAlongEngine(items: items)
        _ = f.begin(now: 0)
        _ = f.perform(.start, shown: f.state, now: 0)
        _ = f.perform(.pause, shown: f.state, now: 1)
        let firstPause = f.stateRevision
        _ = f.perform(.resume, shown: f.state, revision: firstPause, now: 2)
        _ = f.perform(.pause, shown: f.state, now: 2.5)
        check(f.state == .paused(0, resting: false) && f.perform(.resume, shown: f.state, revision: firstPause, now: 3) == nil
              && f.state == .paused(0, resting: false), "a Resume from the first pause's screen does nothing at the second pause")
        check(f.perform(.skip, shown: f.state, revision: firstPause, now: 3) == nil, "…nor a Skip")
        _ = f.perform(.resume, shown: f.state, revision: f.stateRevision, now: 3.5)
        check(f.perform(.pause, shown: .preparing(0), revision: 0, now: 4) != nil && f.state == .paused(0, resting: false),
              "Pause from an old screen still pauses: nothing stands in the way of stopping")
        check(f.perform(.end, shown: .idle, revision: 0, now: 5) != nil && f.state == .canceled, "…and End still ends")
        check(ExerciseStage.follow(f, exercises: ex, now: 5).phase == .ended && !ExerciseStage.follow(f, exercises: ex, now: 5).canEnd,
              "ended early: its own outcome, no End button")

        // Published only when it changes.
        let model = ExerciseStageModel()
        var g = FollowAlongEngine(items: items)
        _ = g.begin(now: 0)
        check(model.update(ExerciseStage.follow(g, exercises: ex, now: 0)), "a new projection is published")
        check(!model.update(ExerciseStage.follow(g, exercises: ex, now: 0.25)), "the same projection a tick later is not")

        // The recorded exercise: the camera's stage, the hand choices, the files.
        let choices = [ExerciseStageChoice(zone: .right, id: "inplace", title: "I'm in place", symbol: "checkmark", primary: true),
                       ExerciseStageChoice(zone: .left, id: "end", title: "End", symbol: "xmark", primary: false)]
        let off = ExerciseStage.recordingStatus(cameraRunning: false, closed: false, recordingSince: nil, segments: [])
        let base = ExerciseStage.follow(FollowAlongEngine(items: items), exercises: ex, now: 0)
        var r = ExerciseStage.recorded(base: base, stage: .setup, choices: choices, revision: 7, recording: off)
        check(r.phase == .setup && r.instruction == .framing && r.actions.map(\.id) == ["choice.end", "choice.inplace"]
              && r.actions.map(\.zone) == [.left, .right] && r.actions[1].token == .choice("inplace", revision: 7),
              "setup: framing, at most two choices, left then right, each with the screen revision")
        check(r.recording?.live == .cameraStarting, "the camera still starting: not 'on', and never REC")
        check(r.setup == nil, "setup without advice yet: nothing to show")
        let lean = ExerciseSetupAdvice.correction(advice: "Step back a little.", icon: "arrow.down")
        r = ExerciseStage.recorded(base: base, stage: .setup, choices: choices, revision: 7, recording: off, setupAdvice: lean)
        check(r.setup == lean, "setup: the one correction the TV and the stand show, large")
        let model2 = ExerciseStageModel()
        check(model2.update(r), "the correction is published")
        check(!model2.update(r), "the same correction again is not published again")
        check(model2.update(ExerciseStage.recorded(base: base, stage: .setup, choices: choices, revision: 7, recording: off, setupAdvice: .good)),
              "a new advice is a new projection")
        r = ExerciseStage.recorded(base: view(15.2), stage: .arming, choices: [], revision: 8, recording: off, setupAdvice: lean)
        check(r.setup == nil, "after setup the advice is gone, even if the session still holds one")
        r = ExerciseStage.recorded(base: base, stage: .setup, choices: choices, revision: 7, recording: off, upperBody: true)
        check(r.upperBody && r.instruction == .framing, "upper-body exercises: the screens say so while getting into place")
        r = ExerciseStage.recorded(base: base, stage: .setup, choices: choices, revision: 7, recording: off)
        check(!r.upperBody, "…and the whole body otherwise")
        let practice = [ExerciseStageChoice(zone: .left, id: "practice.skip", title: "Skip", symbol: "forward.end", primary: false),
                        ExerciseStageChoice(zone: .right, id: "practice.right", title: "Try it here", symbol: "hand.raised", primary: true)]
        r = ExerciseStage.recorded(base: base, stage: .setup, choices: practice, revision: 3, recording: off, practice: 1)
        check(r.phase == .setup && r.instruction == .practice(step: 1) && r.actions.map(\.id) == ["choice.practice.skip", "choice.practice.right"],
              "the first time: a practice choice that navigates nothing, and Skip")
        r = ExerciseStage.recorded(base: view(15.2), stage: .arming, choices: [], revision: 8,
                                   recording: ExerciseStage.recordingStatus(cameraRunning: true, closed: false, recordingSince: nil, segments: [.recording]))
        check(r.phase == .arming && r.instruction == .arming && r.actions.isEmpty && r.recording?.live == .cameraOn,
              "arming: no Begin to press, and no REC until the camera confirms the file")
        var moving = FollowAlongEngine(items: items)
        _ = moving.begin(now: 0); _ = moving.start(now: 0)
        let rec = ExerciseStage.recordingStatus(cameraRunning: true, closed: false, recordingSince: 41.5, segments: [.recording, .saved])
        r = ExerciseStage.recorded(base: ExerciseStage.follow(moving, exercises: ex, now: 1), stage: .follow, choices: [], revision: 9, recording: rec)
        check(r.phase == .moving && r.instruction == .follow(recorded: true) && r.actions.isEmpty && r.phonePause
              && r.recording == ExerciseRecordingStatus(live: .recording(since: 41.5), saving: 0, saved: 1, failed: 0),
              "moving: no hand choices, Pause on the phone, REC from the camera's own start, one video saved")
        r = ExerciseStage.recorded(base: view(15.2), stage: .closing, choices: [], revision: 10,
                                   recording: ExerciseStage.recordingStatus(cameraRunning: true, closed: false, recordingSince: nil, segments: [.saved, .saving, .failed]))
        check(r.phase == .saving && !r.canEnd && r.recording?.saving == 1 && r.recording?.saved == 1 && r.recording?.failed == 1,
              "closing: saving — not 'saved' until each file is; failures counted apart")
        r = ExerciseStage.recorded(base: view(15.2), stage: .closed, choices: choices, revision: 11,
                                   recording: ExerciseStage.recordingStatus(cameraRunning: false, closed: true, recordingSince: nil, segments: [.saved]))
        check(r.actions.isEmpty && r.recording?.live == .cameraOff && r.phase == .ended && r.closed, "closed: no choices, camera off, the summary next")

        // A continuous session: the rest's countdown ends in the next exercise, and the screen says so.
        var c = FollowAlongEngine(items: items, continuous: true)
        func cview(_ t: Double) -> ExerciseStagePresentation { ExerciseStage.follow(c, exercises: ex, now: t) }
        _ = c.begin(now: 0)
        check(cview(0).phase == .ready && cview(0).autoAdvance && !view(0).autoAdvance && ids(cview(0)) == ["follow.start", "follow.skip"],
              "continuous: the first exercise still waits for Begin; the projection says the session runs on by itself")
        _ = c.start(now: 1); _ = c.tick(now: 3.1); _ = c.tick(now: 5.1)
        p = cview(5.1)
        check(p.phase == .resting && p.showsRestClock && p.nextExerciseID == ex[1].id && ids(p) == ["follow.next", "follow.extendRest", "follow.pause"]
              && p.actions[0].title == tr("Start now") && p.actions[0].symbol == "play.fill",
              "continuous rest: the same three actions, the first one named for what it does (Start now)")
        check(FollowAlongButton.buttons(for: .resting(0)).first?.title == tr("Next"), "…and Next when each exercise waits for Begin")
        _ = c.tick(now: 15.2)
        p = cview(15.2)
        check(p.phase == .moving && p.currentExerciseID == ex[1].id && p.instruction == .follow(recorded: false),
              "continuous: the rest that runs out ends in the next exercise")
        // The recorded exercise's start: the countdown on the screen while arming, and nowhere else.
        r = ExerciseStage.recorded(base: cview(0), stage: .arming, choices: [], revision: 12, recording: off, countdown: 3)
        check(r.phase == .arming && r.countdown == 3 && r.actions.isEmpty, "arming: the countdown is on the screen, nothing to press")
        r = ExerciseStage.recorded(base: cview(0), stage: .follow, choices: [], revision: 13, recording: off, countdown: 2)
        check(r.countdown == nil, "outside arming no countdown is shown, even if the session still holds one")
        let model3 = ExerciseStageModel()
        check(model3.update(ExerciseStage.recorded(base: cview(0), stage: .arming, choices: [], revision: 12, recording: off, countdown: 3))
              && !model3.update(ExerciseStage.recorded(base: cview(0), stage: .arming, choices: [], revision: 12, recording: off, countdown: 3))
              && model3.update(ExerciseStage.recorded(base: cview(0), stage: .arming, choices: [], revision: 12, recording: off, countdown: 2)),
              "each count is one new projection (the screen redraws once a count, not with every frame)")
    }
}
