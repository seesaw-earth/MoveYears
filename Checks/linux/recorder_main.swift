// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The recorded exercise's recorder (Features/Exercise/ExerciseRecorder.swift) and its records
// (Models/ExerciseRecord.swift), checked without a camera (Checks/linux/run.sh): the Pose Control plan's CAP-02,
// CAP-03, CAP-05 and CAP-06 at the level of the recorder, and the records' round trip. The camera's real
// callbacks, the movie files and the album are a device test (VALIDATION.md). Also the session's small pure parts
// (RecordedExerciseHelpers.swift): the camera-stall watchdog, the setup advice that holds still, the hand preferences.
import Foundation

private var passed = 0
private func check(_ ok: @autoclosure () -> Bool, _ what: String, line: UInt = #line) {
    guard ok() else { print("✗ \(what) (line \(line))"); exit(1) }
    passed += 1
    print("✓ \(what)")
}

@main struct RecorderHarness {
    static func main() throws {
        normal()
        noStartCue()      // CAP-02
        earlyStop()
        lateCallbacks()
        split()           // CAP-03
        pauseResume()     // CAP-06
        duplicates()      // CAP-05
        cameraStops()
        discarded()
        try records()
        labels()
        watchdog()
        adviceSpeech()
        setupAdvice()
        handPreferences()
        print("recorder: \(passed) checks passed")
    }

    static func normal() {
        var r = ExerciseRecorder()
        let a = UUID()
        check(r.start(a, now: 0).isEmpty, "no file before the camera runs")
        r.cameraReady()
        check(r.start(a, now: 0) == [.beginFile(a)] && !r.isRecording && r.busy, "a file is asked for; not recording yet")
        check(r.started(a, host: 100.0, exact: true) == [.report(.recording(a))] && r.isRecording, "the camera confirms: recording (the start cue may come)")
        check(r.stop(.completed) == [.endFile(a)] && r.capture == .stopping(a), "the exercise ends: the file is ended")
        check(r.stop(.completed).isEmpty, "stopping twice does nothing")
        check(r.finished(a, reachedMax: false) == [.validate(a)] && r.capture == .ready && r.busy, "the file is finished: checked")
        check(r.validated(a, ok: true) == [.commit(a), .report(.saving(a))], "a readable file is saved")
        check(r.committed(a, ok: true) == [.report(.saved(a))] && !r.busy, "saved: nothing under way")
        check(r.segments[a] == ExerciseRecorder.Segment(stage: .saved, startHost: 100, exact: true, end: .completed), "the segment's record")
    }

    /// CAP-02: the camera never confirms: no start cue, the block given up, the person told.
    static func noStartCue() {
        var r = ExerciseRecorder()
        r.cameraReady()
        let a = UUID()
        _ = r.start(a, now: 10)
        check(r.tick(now: 12).isEmpty, "CAP-02: waiting for the camera (2 s)")
        let out = r.tick(now: 13.5)
        check(out == [.endFile(a), .report(.didNotStart(a))] && r.capture == .ready, "CAP-02: after 3 s the block is given up and the person told")
        check(!out.contains(.report(.recording(a))), "CAP-02: no start cue for a recording that did not start")
        // The camera starts after all: the file is ended at once, then kept as a part.
        check(r.started(a, host: 14, exact: false) == [.endFile(a)], "CAP-02: a start after giving up ends that file at once")
        check(r.finished(a, reachedMax: false) == [.validate(a)] && r.validated(a, ok: true).first == .commit(a),
              "CAP-02: its file is still kept (never deleted)")
        check(r.segments[a]?.end == .didNotStart, "CAP-02: marked as not started in time")
        // A file that fails to start at all (finished before started).
        var f = ExerciseRecorder()
        f.cameraReady()
        let b = UUID()
        _ = f.start(b, now: 0)
        check(f.finished(b, reachedMax: false) == [.validate(b)] && f.capture == .ready && f.segments[b]?.end == .didNotStart,
              "CAP-02: a file ended before it started: checked, marked not started")
        check(f.validated(b, ok: false) == [.report(.failed(b))] && !f.busy, "CAP-02: an unreadable file fails; nothing claims it was saved")
    }

    static func earlyStop() {
        var r = ExerciseRecorder()
        r.cameraReady()
        let a = UUID()
        _ = r.start(a, now: 0)
        check(r.stop(.ended).isEmpty, "a stop before the camera confirmed the start waits")
        check(r.started(a, host: 1, exact: true) == [.report(.recording(a)), .endFile(a)], "and is applied as soon as it does")
        check(r.segments[a]?.end == .ended, "with the reason asked for")
    }

    static func lateCallbacks() {
        var r = ExerciseRecorder()
        r.cameraReady()
        let a = UUID(), b = UUID()
        _ = r.start(a, now: 0)
        _ = r.started(a, host: 1, exact: false)
        _ = r.stop(.completed)
        _ = r.finished(a, reachedMax: false)
        _ = r.start(b, now: 5)
        _ = r.started(b, host: 6, exact: true)
        // Late callbacks of a's file while b records.
        check(r.started(a, host: 1.02, exact: true).isEmpty && r.capture == .recording(b), "a late start of the earlier file changes nothing now")
        check(r.segments[a]?.startHost == 1.02 && r.segments[a]?.exact == true, "but its exact first-frame time is kept")
        check(r.finished(a, reachedMax: false).isEmpty && r.capture == .recording(b), "a repeated finish of the earlier file does not end the current one")
        check(r.started(UUID(), host: 7, exact: true).first.map { if case .endFile = $0 { return true } else { return false } } ?? false,
              "a file nobody asked for is ended")
        check(r.isRecording && r.current == b, "the current file records on")
    }

    /// CAP-03: a file reaching its longest length while the exercise runs: the session starts the next one.
    static func split() {
        var r = ExerciseRecorder()
        r.cameraReady()
        let a = UUID(), b = UUID()
        _ = r.start(a, now: 0)
        _ = r.started(a, host: 0.1, exact: true)
        let out = r.finished(a, reachedMax: true)
        check(out == [.validate(a), .report(.split(a))] && r.segments[a]?.end == .split, "CAP-03: the longest length ends the file, marked as split")
        check(r.start(b, now: 600.2) == [.beginFile(b)], "CAP-03: the next segment starts")
        _ = r.started(b, host: 600.4, exact: true)
        check(r.isRecording && r.current == b, "CAP-03: the exercise goes on in the next file")
        // The gap between the files is what their times say (first file 0.1 … 600.1 in this example).
        check(r.segments[b]?.startHost == 600.4, "CAP-03: the second file's start time gives the gap")
    }

    /// CAP-06: a pause ends the segment as a part; resuming starts a new one.
    static func pauseResume() {
        var r = ExerciseRecorder()
        r.cameraReady()
        let a = UUID(), b = UUID()
        _ = r.start(a, now: 0)
        _ = r.started(a, host: 0, exact: true)
        check(r.stop(.paused) == [.endFile(a)], "CAP-06: pause ends the file")
        check(r.start(b, now: 1).isEmpty, "CAP-06: no new file before the paused one is finished")
        _ = r.finished(a, reachedMax: false)
        check(r.segments[a]?.end == .paused, "CAP-06: kept as a part, marked paused")
        check(r.start(b, now: 20) == [.beginFile(b)], "CAP-06: resume: a new file")
        _ = r.started(b, host: 20, exact: true)
        check(r.segments.count == 2 && r.segments[b]?.stage == .recording, "CAP-06: two files, nothing stitched")
    }

    /// CAP-05: repeated callbacks save once.
    static func duplicates() {
        var r = ExerciseRecorder()
        r.cameraReady()
        let a = UUID()
        _ = r.start(a, now: 0)
        _ = r.started(a, host: 0, exact: false)
        check(r.started(a, host: 0.03, exact: true).isEmpty, "CAP-05: a second start callback adds no cue")
        _ = r.stop(.completed)
        check(r.finished(a, reachedMax: false) == [.validate(a)], "CAP-05: finished")
        check(r.finished(a, reachedMax: false).isEmpty, "CAP-05: finished again: nothing")
        check(r.validated(a, ok: true).first == .commit(a), "CAP-05: one commit")
        check(r.validated(a, ok: true).isEmpty, "CAP-05: checked again: no second commit")
        check(r.committed(a, ok: true) == [.report(.saved(a))] && r.committed(a, ok: true).isEmpty, "CAP-05: saved once")
        check(r.start(a, now: 9).isEmpty, "CAP-05: the same ID never starts a second file")
    }

    static func cameraStops() {
        var r = ExerciseRecorder()
        r.cameraReady()
        let a = UUID()
        _ = r.start(a, now: 0)
        _ = r.started(a, host: 0, exact: true)
        check(r.cameraStopped() == [.endFile(a)] && r.capture == .off && r.busy, "the camera stops: the file ends as interrupted, still to be saved")
        check(r.segments[a]?.end == .interrupted, "marked interrupted")
        check(r.finished(a, reachedMax: false) == [.validate(a)], "its file is still checked and saved")
        check(r.start(UUID(), now: 1).isEmpty, "no new file without a camera")
    }

    /// A file started ahead of the movement (with the countdown, or near the end of a continuous rest) in which the
    /// movement never began: it holds no exercise and is not kept — nor reported as a failure.
    static func discarded() {
        var r = ExerciseRecorder()
        r.cameraReady()
        let a = UUID()
        _ = r.start(a, now: 0)
        _ = r.started(a, host: 10, exact: true)
        check(r.discard(a).isEmpty && r.isRecording, "a file still recording cannot be discarded")
        check(r.stop(.ended) == [.endFile(a)], "the movement is not coming: the file is ended")
        check(r.discard(a).isEmpty, "…nor one that is still being ended")
        check(r.finished(a, reachedMax: false) == [.validate(a)] && r.busy, "finished: to be checked")
        check(r.discard(a) == [.report(.discarded(a))] && r.segments[a]?.stage == .discarded && !r.busy,
              "holding no exercise, it is discarded: nothing saved, nothing under way, not a failure")
        check(r.validated(a, ok: true).isEmpty && r.committed(a, ok: true).isEmpty && r.discard(a).isEmpty,
              "a discarded file is never saved afterwards, and is discarded once")
        // The camera is free again at once: the next file starts.
        let b = UUID()
        check(r.start(b, now: 5) == [.beginFile(b)], "the next file can start")
        _ = r.started(b, host: 20, exact: true)
        _ = r.stop(.completed); _ = r.finished(b, reachedMax: false)
        check(r.validated(b, ok: true) == [.commit(b), .report(.saving(b))] && r.committed(b, ok: true) == [.report(.saved(b))],
              "…and is saved as usual")
        // Given up before the camera confirmed (never started), then finished late: still only checked or discarded once.
        let c = UUID()
        _ = r.start(c, now: 30)
        _ = r.stop(.ended)
        check(r.started(c, host: 31, exact: false) == [.report(.recording(c)), .endFile(c)], "a stop asked before the confirmation is applied at it")
        _ = r.finished(c, reachedMax: false)
        check(r.discard(c) == [.report(.discarded(c))] && !r.busy, "its file, holding nothing, is discarded")
    }

    /// The labels of a video's time: where each demonstration of the exercise falls in the file.
    static func labels() {
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }
        var w = MovementWindow(start: 2.4, end: 20.4, clock: "exact")
        check(w.demonstrations().isEmpty, "a window written before the timing was kept: no demonstration labels")
        w.cycleSeconds = 6; w.rate = 1; w.position = 0; w.cycles = 3
        var d = w.demonstrations()
        check(d.map(\.number) == [1, 2, 3] && near(d[0].start, 2.4) && near(d[0].end, 8.4) && near(d[1].end, 14.4) && near(d[2].end, 20.4),
              "three demonstrations of 6 s from the window's start")
        w.rate = 0.7
        d = w.demonstrations()
        check(d.map(\.number) == [1, 2, 3] && near(d[0].end, 2.4 + 6 / 0.7) && near(d[1].end, 2.4 + 12 / 0.7) && near(d[2].end, 20.4),
              "slower pace: each demonstration lasts longer; the window's end cuts the last")
        // Part-way (after a pause): the rest of demonstration 2, then demonstration 3.
        w = MovementWindow(start: 1.0, end: 9.0, clock: "exact")
        w.cycleSeconds = 6; w.rate = 1; w.position = 10; w.cycles = 3
        d = w.demonstrations()
        check(d.map(\.number) == [2, 3] && near(d[0].start, 1) && near(d[0].end, 3) && near(d[1].end, 9), "a window that began part-way starts with the rest of that demonstration")
        // Still open (the file is being written): up to the file's end, when given.
        w = MovementWindow(start: 3, end: nil, clock: "estimated")
        w.cycleSeconds = 2; w.rate = 1; w.position = 0; w.cycles = 2
        check(w.demonstrations().isEmpty && w.demonstrations(until: 6).map(\.number) == [1, 2] && near(w.demonstrations(until: 6)[1].end, 6),
              "an open window is labelled up to the file's end")
        check(w.demonstrations(until: 60).count == 2 && near(w.demonstrations(until: 60)[1].end, 7), "never more demonstrations than the exercise plays")
        w.end = 4
        check(w.demonstrations().map(\.number) == [1] && near(w.demonstrations()[0].end, 4), "ended early (a pause): the part that played")
        w.cycleSeconds = 0
        check(w.demonstrations().isEmpty, "no length, no labels")
        // The record round-trips with the timing, and reads a window written before it.
        let old = Data(#"{"start":1.5,"end":9,"source":"session","clock":"exact"}"#.utf8)
        let decoded = try? JSONDecoder().decode(MovementWindow.self, from: old)
        check(decoded?.start == 1.5 && decoded?.cycleSeconds == nil && decoded?.cycles == nil, "an earlier record's window is read as it is")
        var full = MovementWindow(start: 1, end: 5, clock: "exact")
        full.cycleSeconds = 2; full.rate = 0.7; full.position = 0; full.cycles = 2
        let again = try? JSONDecoder().decode(MovementWindow.self, from: JSONEncoder().encode(full))
        check(again == full, "the timing is kept with the window")
        let status = try? JSONDecoder().decode([RecordingSegmentRecord.Status].self, from: Data(#"["discarded","saved"]"#.utf8))
        check(status == [.discarded, .saved], "a discarded file's status is kept in the record")
    }

    static func records() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mw-recorder-\(UUID().uuidString)")
        setenv("HOME", dir.path, 1)
        try LocalFiles.prepare()
        let seg = UUID()
        var rec = ExerciseSessionRecord(id: UUID(), startedAt: Date(timeIntervalSince1970: 1_800_000_000), title: "Neck",
                                        items: [.init(exerciseID: "deskbreak_neck_nod", cycles: 3, cycleSeconds: 6, restSeconds: 20)],
                                        pace: "normal")
        var attempt = ExerciseAttemptRecord(id: UUID(), exerciseID: "deskbreak_neck_nod", ordinal: 0, cycles: 3, startedAt: rec.startedAt)
        attempt.segments.append(RecordingSegmentRecord(id: seg, fileName: ExerciseSessionStore.videoName(seg), startHost: 12.5, startExact: true,
                                                       movement: [MovementWindow(start: 1.5, end: 19.5, clock: "exact")]))
        rec.attempts.append(attempt)
        for i in 0..<(ExerciseSessionRecord.maxEvents + 50) { rec.log("event \(i)") }
        check(rec.events.count == ExerciseSessionRecord.maxEvents && rec.events.last?.what == "event 449", "the event list stays bounded")
        try ExerciseSessionStore.save(rec)
        check(ExerciseSessionStore.load(rec.id) == rec, "a record round-trips")
        check(ExerciseSessionStore.segmentID(fromVideo: ExerciseSessionStore.videoName(seg)) == seg, "a video's name gives its segment")
        check(ExerciseSessionStore.segmentID(fromVideo: "recording-\(seg).mov") == nil, "other videos are not exercise segments")
        check(ExerciseSessionStore.link(forSegment: seg) == ExerciseLink(sessionID: rec.id, attemptID: attempt.id, segmentID: seg, exerciseID: "deskbreak_neck_nod"),
              "after a crash, a video finds its session and exercise")
        try Data("not json".utf8).write(to: LocalFiles.url(ExerciseSessionStore.fileName(UUID())))
        check(ExerciseSessionStore.all().count == 1, "an unreadable record is left alone (not deleted, not read)")
        // An older album decodes without the new fields; a memory with them round-trips.
        var m = Memory(id: seg, date: Date(timeIntervalSince1970: 1_800_000_000), title: "", duration: 20, filename: ExerciseSessionStore.videoName(seg))
        let plain = try JSONEncoder().encode(m)
        check((try? JSONDecoder().decode(Memory.self, from: plain))?.exercise == nil, "a memory without the new fields decodes")
        m.exercise = ExerciseLink(sessionID: rec.id, attemptID: attempt.id, segmentID: seg, exerciseID: "deskbreak_neck_nod")
        m.analysisPin = PinnedAnalysis(purpose: .exerciseMovementReview, estimatorID: "instanthmr-medium", pinnedAt: Date(timeIntervalSince1970: 0), blocked: .modelUnavailable)
        let decoded = try JSONDecoder().decode(Memory.self, from: JSONEncoder().encode(m))
        check(decoded.exercise == m.exercise && decoded.analysisPin == m.analysisPin, "a memory's exercise link and pinned analysis round-trip")
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: RecordedExerciseHelpers.swift (UX roadmap 3.4, 3.5)

    static func watchdog() {
        var w = FreshSampleWatchdog(grace: 3, start: 100)
        check(w.check(now: 102.9) == nil && !w.stalled, "no frame yet, within the grace interval: not stalled")
        check(w.check(now: 103.1) == .stalled && w.stalled, "no frame at all for longer than the grace: stalled (the session pauses)")
        check(w.check(now: 110) == nil, "said once, not every tick")
        check(w.sample(at: 99) == nil && w.stalled, "a late frame from before the stall does not end it")
        check(w.sample(at: 110.5) == .recovered && !w.stalled && w.last == 110.5, "a new frame: recovered")
        var v = FreshSampleWatchdog(grace: 3, start: 0)
        _ = v.sample(at: 1); _ = v.sample(at: 2)
        check(v.check(now: 4.9) == nil && v.check(now: 5.1) == .stalled, "measured from the last frame's own time")
        check(v.sample(at: 0.5) == nil && v.last == 2 && v.check(now: 5.2) == nil && v.stalled,
              "an old, late frame neither ends the stall nor moves the last frame's time")
        check(v.sample(at: 6) == .recovered && v.check(now: 8) == nil, "a new frame ends the stall")
    }

    static func setupAdvice() {
        var h = SetupAdviceHold(clearAfter: 1.0, goodAfter: 1.0)
        let tooClose = (kind: 5, severity: 2), offCenter = (kind: 9, severity: 1), dark = (kind: 3, severity: 2)
        check(h.update(issues: [], fresh: false, now: 0) == .waiting, "no recent frame: waiting for the camera, not 'good'")
        check(h.update(issues: [offCenter], fresh: true, now: 1) == .correction(9), "one correction at a time")
        check(h.update(issues: [offCenter, tooClose].sorted { $0.severity > $1.severity }, fresh: true, now: 1.2) == .correction(5),
              "a more serious one replaces it at once")
        check(h.update(issues: [dark, tooClose], fresh: true, now: 1.4) == .correction(5), "an equally serious one does not make it flicker")
        check(h.update(issues: [dark], fresh: true, now: 1.6) == .correction(5), "the shown one gone a moment: still shown")
        check(h.update(issues: [dark], fresh: true, now: 2.5) == .correction(3), "…then the next one")
        check(h.update(issues: [], fresh: true, now: 2.7) == .correction(3), "all fixed: the last one stays a moment")
        check(h.update(issues: [], fresh: true, now: 3.6) == .settling, "then nothing new")
        check(h.update(issues: [], fresh: true, now: 4.7) == .good, "'good' only after good samples held")
        check(h.update(issues: [offCenter], fresh: true, now: 4.8) == .correction(9), "a new problem shows at once")
        check(h.update(issues: [offCenter], fresh: false, now: 4.9) == .waiting, "frames stop: waiting again")
    }

    static func adviceSpeech() {
        var s = SetupAdviceSpeech(gap: 4, repeatAfter: 12, maxTimes: 3)
        let head = "Raise the phone or tilt it up a little.", tilt = "Straighten it so the floor looks level."
        check(s.shouldSay(head, minor: false, now: 0), "a correction is said")
        check(!s.shouldSay(head, minor: false, now: 5) && !s.shouldSay(tilt, minor: true, now: 2), "not again too soon; nothing new right after")
        check(s.shouldSay(tilt, minor: true, now: 5) && !s.shouldSay(tilt, minor: true, now: 60), "a minor one is said once only")
        check(s.shouldSay(head, minor: false, now: 20) && s.shouldSay(head, minor: false, now: 40), "the same blocking one again after a while…")
        check(!s.shouldSay(head, minor: false, now: 80) && !s.shouldSay(head, minor: false, now: 200), "…three times in all, then only on the screen")
        s.reset()
        check(s.shouldSay(head, minor: false, now: 201), "a new station: it may be said again")
        s.spoke(at: 210)
        check(!s.shouldSay(tilt, minor: true, now: 212) && s.shouldSay(tilt, minor: true, now: 215), "after the 'good' line, the next waits the gap")
    }

    static func handPreferences() {
        let suite = "movewell.check.handcontrol"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        check(HandControlPreferences.profile(d) == InteractionProfile() && InteractionProfile().dwellSeconds == 1.2,
              "default: either hand, 1.2 s")
        d.set("left", forKey: HandControlPreferences.handKey)
        d.set(1.5, forKey: HandControlPreferences.dwellKey)
        check(HandControlPreferences.profile(d).hand == .left && HandControlPreferences.profile(d).dwellSeconds == 1.5, "the chosen hand and hold time")
        d.set(9.0, forKey: HandControlPreferences.dwellKey)
        d.set("feet", forKey: HandControlPreferences.handKey)
        check(HandControlPreferences.profile(d) == InteractionProfile(), "values outside the offered ones are not used")
        check(!HandControlPreferences.practiceDone(d), "the practice is offered until done or skipped")
        HandControlPreferences.setPracticeDone(true, d)
        check(HandControlPreferences.practiceDone(d), "…then not again (Settings can offer it again)")
        d.removePersistentDomain(forName: suite)
    }
}
