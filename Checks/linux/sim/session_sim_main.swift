// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The recorded exercise's session, run for real (Checks/linux/session-sim.sh): the app's own RecordedExerciseSession,
// FollowAlongSession and engine, ExerciseRecorder and PoseInteraction, in real time, against a camera that starts and
// finishes files after a delay (sim/session_standins.swift) and a person made of keypoints. It checks what the unit
// checks cannot: the order of things between "I'm ready" and the first movement, a continuous session's next file
// before the rest ends, a camera that is late or never confirms, a hand that stays up, and what is saved or removed.
// It is not the camera, the movie files or the album: those are a device test (VALIDATION.md).
import Foundation
import Combine

private struct LibraryFile: Decodable { let exercises: [Exercise] }

private var passed = 0
@MainActor private func check(_ ok: @autoclosure () -> Bool, _ what: String, line: UInt = #line) {
    guard ok() else { print("✗ \(what) (line \(line))"); exit(1) }
    passed += 1
    print("✓ \(what)")
}

/// The person in the camera's picture (17 keypoints; x across the width, y down, both 0 … 1).
private enum Hand { case lowered, unseen, onRight }
private func person(_ hand: Hand, hips: Bool) -> LivePose {
    let aspect = 9.0 / 16
    var k = [LiveKeypoint](repeating: LiveKeypoint(x: 0, y: 0, c: 0), count: LJ.count)
    func set(_ i: Int, _ x: Double, _ y: Double) { k[i] = LiveKeypoint(x: Float(x / aspect), y: Float(y), c: 0.9) }
    let cx = 0.28, half = 0.06, sy = 0.35, torso = hips ? 0.22 : 0.12 * 1.35
    set(LJ.nose, cx, sy - 0.12)
    // Facing the camera: the person's right shoulder on the picture's left.
    set(LJ.rShoulder, cx - half, sy)
    set(LJ.lShoulder, cx + half, sy)
    if hips {
        set(LJ.rHip, cx - half + 0.01, sy + torso)
        set(LJ.lHip, cx + half - 0.01, sy + torso)
    }
    switch hand {
    case .lowered:
        set(LJ.rWrist, cx - half - 0.1 * torso, sy + torso)
        set(LJ.lWrist, cx + half + 0.1 * torso, sy + torso)
    case .unseen:
        break                                             // at a table: the lowered hands are out of the picture
    case .onRight:
        // The right hand raised to the screen's right (a mirrored screen): the picture's left.
        set(LJ.rWrist, cx - half - 0.5 * torso, sy + 0.15 * torso)
    }
    return LivePose(keypoints: k)
}

/// One session with its camera, its store and the person in front of it.
@MainActor private final class Run {
    let follow: FollowAlongSession
    let session: RecordedExerciseSession
    let store = LocalStore()
    var pose: LivePose?
    var counts: [Int] = []
    private var feeder: Task<Void, Never>?
    private var link: AnyCancellable?
    var camera: CameraController { session.camera }
    var now: Double { LivePipeline.hostNow }

    init(_ exercises: [Exercise], continuous: Bool, rest: Int = 5, cycles: Int = 3, hips: Bool = false, coaching: Bool = false) {
        let plan = FollowAlongPlan(title: "Simulation", exercises: exercises, cycles: exercises.map { _ in cycles }, restSeconds: rest,
                                   pace: .normal, isRoutine: true, continuous: continuous)
        follow = FollowAlongSession(title: plan.title, exercises: exercises, items: plan.items, pace: plan.pace,
                                    continuous: plan.playsContinuously, coaching: coaching)
        follow.begin()
        session = RecordedExerciseSession(follow: follow, plan: plan, store: store)
        pose = person(.unseen, hips: hips)
        link = session.$countdown.sink { [weak self] c in
            guard let self, let c, self.counts.last != c else { return }
            self.counts.append(c)
        }
        session.start()
        // The live pose: fifteen frames a second.
        feeder = Task { @MainActor [weak self] in
            var subject = 1
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 66_000_000)
                guard let self else { return }
                subject = 1
                self.session.live.onResult?(LiveResult(hostTime: LivePipeline.hostNow, pose: self.pose, aspect: 9.0 / 16,
                                                       people: self.pose == nil ? 0 : 1, picture: nil, subject: subject))
            }
        }
    }

    func stop() { feeder?.cancel(); link = nil }

    /// Wait (at most `timeout` seconds) until `condition`; the time it took, or nil.
    func wait(_ timeout: Double, _ condition: () -> Bool) async -> Double? {
        let start = now
        while now - start < timeout {
            if condition() { return now - start }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition() ? now - start : nil
    }
    func sleep(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

    func touch(_ id: String) { session.choose(id, shownRevision: session.revision) }
    var choiceIDs: Set<String> { Set(session.choices.values.map(\.id)) }
    var playing: Int? { if case .playing(let i) = follow.state { return i } else { return nil } }
    func segments(_ exercise: Int) -> [RecordingSegmentRecord] {
        session.record.attempts.filter { $0.ordinal == exercise }.flatMap(\.segments)
    }
    func movFiles() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: LocalFiles.root.path)) ?? []).filter { $0.hasSuffix(".mov") }.sorted()
    }
    /// The setup with a person in view and the camera running, then "I'm in place" by touch.
    func inPlace() async {
        let ready = await wait(3) { self.camera.running && self.choiceIDs == ["end", "inplace"] && self.session.lastFrameHost != nil }
        check(ready != nil, "the setup: the camera runs, the person is seen, End and I'm in place are offered")
        touch("inplace")
    }
    /// End from the phone, Finish, and the camera closed.
    func finish() async {
        follow.command(.end, shown: follow.state)
        let offered = await wait(2) { self.choiceIDs == ["finish"] }
        check(offered != nil, "ended from the phone: Finish is offered")
        touch("finish")
        let closed = await wait(8) { self.session.closed }
        check(closed != nil && !camera.running, "Finish: the last file is dealt with, then the camera stops")
        stop()
    }
}

@main struct SessionSimulation {
    @MainActor static func main() async {
        // The practice has been done; cues are not spoken twice by anything here.
        UserDefaults.standard.set(true, forKey: HandControlPreferences.practiceDoneKey)
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MOVEWELL_ROOT"]! + "/MoveWell/Features/Exercise/Library/motions.json")
        let library = try! JSONDecoder().decode(LibraryFile.self, from: Data(contentsOf: url)).exercises
        func exercise(_ id: String) -> Exercise { library.first { $0.id == id }! }
        let neck = [exercise("deskbreak_chair_neck_turn"), exercise("deskbreak_chair_neck_nod")]
        check(ExerciseFraming.of(neck) == .upperBody, "two seated neck exercises: the camera needs the upper body only")

        // MOVEWELL_SIM_ONLY=longest,late … runs some of the scenarios (for finding a fault); all of them otherwise.
        let only = Set((ProcessInfo.processInfo.environment["MOVEWELL_SIM_ONLY"] ?? "").split(separator: ",").map(String.init))
        func wanted(_ name: String) -> Bool { only.isEmpty || only.contains(name) }
        if wanted("continuous") { await continuous(neck) }
        if wanted("hand") { await handAndSlowCamera(neck) }
        if wanted("hover") { await screenChangesUnderAHand(neck) }
        if wanted("late") { await cameraIsLate(neck) }
        if wanted("fails") { await cameraFails(neck) }
        if wanted("longest") { await longestFile(neck) }
        if wanted("ended") { await endedDuringTheCountdown(neck) }
        print("session simulation: \(passed) checks passed\(only.isEmpty ? "" : " — ONLY \(only.sorted().joined(separator: ", "))") (the real session, Follow Along, recorder and hand control against a simulated camera, in real time)")
    }

    // MARK: several exercises in a row

    @MainActor static func continuous(_ exercises: [Exercise]) async {
        print("— a continuous session of two exercises, by touch")
        let r = Run(exercises, continuous: true, coaching: true)
        check(r.follow.caption.contains(ExerciseCoach.how(exercises[0].id) ?? "✗") && r.follow.caption.hasPrefix(exercises[0].name.current),
              "with coaching, the first exercise is introduced by its name and how it goes")
        check(r.follow.engine.continuous && r.session.record.continuous == true, "the session is continuous, and its record says so")
        await r.inPlace()
        let t0 = r.now
        // From "I'm in place" to the first movement: the file is asked for at once and the count is on the screen.
        check(r.session.stage == .arming(.start) && r.session.countdown == 5 && r.choiceIDs.isEmpty,
              "I'm in place: the count starts at 5 at once, with nothing more to choose")
        check(r.camera.files.count == 1 && r.camera.files[0].asked - t0 < 0.05, "…and the camera is asked for the file in the same moment")
        check(r.follow.state == .preparing(0), "the figure does not move during the count")
        let began = await r.wait(8) { r.playing == 0 }
        check(began.map { $0 >= 4.9 && $0 <= 5.5 } ?? false, "the first exercise begins when the count ends (5 s; took \(began.map { String(format: "%.2f", $0) } ?? "–") s)")
        check(r.counts == [5, 4, 3, 2, 1] && r.session.countdown == nil, "the count showed 5, 4, 3, 2, 1 and is gone")
        let tPlay0 = r.now
        var first = r.segments(0)
        check(first.count == 1 && first[0].movement.count == 1 && first[0].movement[0].end == nil, "its file has one movement window, open")
        let started0 = r.camera.files[0].started ?? .infinity
        check(abs(first[0].movement[0].start - (tPlay0 - started0)) < 0.2 && first[0].movement[0].start > 4,
              "the window starts where the movement began in the file (about \(String(format: "%.1f", first[0].movement[0].start)) s in: the count is filmed)")
        check(first[0].movement[0].cycleSeconds == exercises[0].durationSeconds && first[0].movement[0].cycles == 3 && first[0].movement[0].position != nil,
              "the window carries how its demonstrations run (the video's labels)")
        // Skip from the phone: a rest, then the next exercise by itself.
        await r.sleep(1.5)
        r.follow.command(.skip, shown: r.follow.state)
        let tSkip = r.now
        check(r.follow.state == .resting(0) && (r.follow.restRemainingNow ?? 0) > 4.8, "skipped: a rest of five seconds, not the next exercise at once")
        _ = await r.wait(1) { r.choiceIDs == ["more", "next"] }
        check(r.session.choices[.right]?.title == tr("Start now"), "the rest offers +30 s and Start now")
        let saved = await r.wait(4) { r.store.registered.count == 1 }
        first = r.segments(0)
        check(saved != nil && first[0].status == .saved && first[0].movement[0].end != nil, "the first exercise's video is saved, its window closed")
        check(r.store.registered[0].title == exercises[0].name.current && r.store.registered[0].context == .sitting
              && r.store.registered[0].exercise?.exerciseID == exercises[0].id, "it is filed under the exercise's name, as seated, linked to the exercise")
        let asked = await r.wait(5) { r.camera.files.count == 2 }
        let askedAt = r.now - tSkip
        check(asked != nil && askedAt > 2.0 && askedAt < 3.1, "the next file is asked for about 2.5 s before the rest ends (\(String(format: "%.2f", askedAt)) s into the rest)")
        check(r.follow.state == .resting(0), "…while the rest still runs")
        let next = await r.wait(5) { r.playing == 1 }
        let nextAt = r.now - tSkip
        check(next != nil && nextAt > 4.8 && nextAt < 5.6, "the next exercise begins by itself when the rest ends (\(String(format: "%.2f", nextAt)) s)")
        let tPlay1 = r.now
        check(r.follow.caption == tr("%@ Follow the figure, slowly.", ExerciseCoach.how(exercises[1].id) ?? "✗"),
              "…and the coach says how the next one goes as it begins (a continuous session has no Get ready before it)")
        let marked = await r.wait(0.5) { r.segments(1).first?.movement.count == 1 }
        let second = r.segments(1)
        check(marked != nil && second.count == 1, "its file — started during the rest — is the second exercise's, with its movement window")
        let started1 = r.camera.files[1].started ?? .infinity
        check(started1 < tPlay1 && abs(second[0].movement[0].start - (tPlay1 - started1)) < 0.3, "the camera had confirmed it before the figure moved")
        // Pause from the phone, then Resume: a short count, a new file.
        await r.sleep(1.2)
        r.session.pauseFromPhone()
        let paused = await r.wait(1) { r.choiceIDs == ["end", "resume"] }
        check(paused != nil && r.follow.state == .paused(1, resting: false), "paused from the phone: End and Resume")
        _ = await r.wait(3) { r.store.registered.count == 2 }
        check(r.store.registered.count == 2, "the paused part is saved")
        r.counts = []
        r.touch("resume")
        let tResume = r.now
        check(r.session.stage == .arming(.resume) && r.session.countdown == 3 && r.camera.files.count == 3, "Resume: a count of 3 and a new file at once")
        let resumed = await r.wait(5) { r.playing == 1 }
        check(resumed.map { $0 >= 2.0 && $0 <= 2.7 } ?? false, "the exercise goes on after the count (\(String(format: "%.2f", r.now - tResume)) s)")
        let parts = r.segments(1)
        check(parts.count == 2 && parts[1].movement.count == 1 && (parts[1].movement[0].position ?? 0) > 0.5,
              "the second file of the same exercise, its window knowing where in the demonstrations it took up")
        await r.sleep(1.0)
        await r.finish()
        let all = await r.wait(4) { r.store.registered.count == 3 }
        check(all != nil && r.session.saved == 3 && r.movFiles().count == 3, "three videos saved, none lost, none extra")
        let record = ExerciseSessionStore.load(r.session.record.id)
        check(record?.attempts.flatMap(\.segments).map(\.status) == [.saved, .saved, .saved] && record?.continuous == true,
              "the session's record on disk has the three files, saved")
        check(!r.store.captureActive, "the analysis may run again")
        check(VoiceGuide.said.contains(tr("Lower your hand. It starts after the countdown.")), "the count is announced")
    }

    // MARK: by hand, a slow camera, a hand that stays up

    @MainActor static func handAndSlowCamera(_ exercises: [Exercise]) async {
        print("— one exercise at a time, chosen by hand; the camera is slow; the hand stays up")
        let r = Run(exercises, continuous: false)
        r.camera.startDelay = 2.8
        await r.inPlace()
        check(r.session.stage == .follow && r.follow.state == .preparing(0) && r.choiceIDs == ["skip", "ready"] && r.camera.files.isEmpty,
              "not continuous: I'm in place shows Get ready with Skip and I'm ready; nothing is filmed yet")
        // The hands are on the table, out of the picture: after a moment that counts as lowered, and a hand may choose.
        let armed = await r.wait(3) { r.session.interaction.phase == .idle }
        check(armed != nil, "hands out of the picture at a table count as lowered (after \(armed.map { String(format: "%.1f", $0) } ?? "–") s)")
        // The right hand goes up to "I'm ready" and stays there.
        r.pose = person(.onRight, hips: false)
        let chosen = await r.wait(8) { r.session.stage == .arming(.start) }
        check(chosen != nil, "the raised hand chooses I'm ready (after \(chosen.map { String(format: "%.1f", $0) } ?? "–") s)")
        let t0 = r.now
        check(r.session.countdown == 3 && r.camera.files.count == 1 && r.camera.files[0].asked - t0 < 0.05, "a count of 3 and the file asked for, at once")
        let began = await r.wait(8) { r.playing == 0 }
        let started = r.camera.files[0].started ?? .infinity
        check(began != nil && r.now - started >= 0.3 && r.now - started < 0.7,
              "a slow camera: the figure waits for the confirmed file (began \(String(format: "%.2f", began ?? 0)) s after the choice, \(String(format: "%.2f", r.now - started)) s after the file started)")
        check(r.counts == [3, 2, 1], "the count held on 1 meanwhile")
        check(r.pose == person(.onRight, hips: false), "the hand never came down: the start did not wait for it")
        // The next Get ready comes up under the raised hand: it must not be chosen by a hand that has not come down.
        await r.sleep(1.0)
        r.follow.command(.skip, shown: r.follow.state)
        let ready = await r.wait(1) { r.follow.state == .preparing(1) && r.choiceIDs == ["skip", "ready"] }
        check(ready != nil, "skipped, not continuous: Get ready for the next exercise")
        await r.sleep(3.0)
        check(r.session.stage == .follow && r.follow.state == .preparing(1), "the hand still up from before chooses nothing")
        // At a table the lowered hand leaves the picture; raised again, it chooses.
        r.pose = person(.unseen, hips: false)
        let released = await r.wait(3) { r.session.interaction.phase == .idle }
        check(released.map { $0 < 1.3 } ?? false, "the hand lowered out of the picture counts as lowered within about a second (\(released.map { String(format: "%.1f", $0) } ?? "–") s)")
        r.pose = person(.onRight, hips: false)
        let again = await r.wait(8) { r.session.stage == .arming(.start) }
        check(again != nil, "lowered out of the picture, then raised again: it chooses (after \(again.map { String(format: "%.1f", $0) } ?? "–") s)")
        let second = await r.wait(8) { r.playing == 1 }
        check(second != nil && r.segments(1).first?.movement.count == 1, "the second exercise begins in its own file")
        await r.sleep(0.5)
        await r.finish()
        let all = await r.wait(4) { r.store.registered.count == 2 }
        check(all != nil && r.session.saved == 2, "both videos saved")
    }

    // MARK: the screen changes under a raised hand

    @MainActor static func screenChangesUnderAHand(_ exercises: [Exercise]) async {
        print("— a rest ends under a hand that is on its way to a choice")
        // One demonstration of the nod (4.8 s), a rest of 4 s, then Get ready for the next exercise.
        let r = Run([exercises[1], exercises[0]], continuous: false, rest: 4, cycles: 1)
        await r.inPlace()
        r.touch("ready")
        let began = await r.wait(5) { r.playing == 0 }
        check(began != nil, "the exercise begins")
        let rest = await r.wait(8) { r.follow.state == .resting(0) }
        check(rest != nil && r.choiceIDs == ["more", "next"], "its one demonstration ends in a rest: +30 s rest and Next")
        // The hand goes up to "Next" a second before the rest ends: too late to choose it.
        _ = await r.wait(4) { (r.follow.restRemainingNow ?? 9) < 1.1 }
        check(r.session.interaction.phase == .idle, "the hands were down: a hand may choose")
        r.pose = person(.onRight, hips: false)
        let ready = await r.wait(3) { r.follow.state == .preparing(1) && r.choiceIDs == ["skip", "ready"] }
        check(ready != nil && r.session.stage == .follow, "the rest ends first: Get ready, with I'm ready where Next was")
        await r.sleep(3.0)
        check(r.session.stage == .follow && r.follow.state == .preparing(1) && r.camera.files.count == 1,
              "the hand that was on its way to Next does not choose I'm ready: it must come down first")
        r.pose = person(.unseen, hips: false)
        _ = await r.wait(3) { r.session.interaction.phase == .idle }
        r.pose = person(.onRight, hips: false)
        let chosen = await r.wait(6) { r.session.stage == .arming(.start) }
        check(chosen != nil, "lowered and raised again: I'm ready")
        await r.finish()
    }

    // MARK: the camera is late with the next file

    @MainActor static func cameraIsLate(_ exercises: [Exercise]) async {
        print("— a continuous session; the camera is late with the next exercise's file")
        let r = Run(exercises, continuous: true)
        await r.inPlace()
        let began = await r.wait(8) { r.playing == 0 }
        check(began != nil, "the first exercise begins")
        await r.sleep(1.0)
        r.camera.startDelay = 4.0                         // longer than the recorder waits (3 s)
        r.follow.command(.skip, shown: r.follow.state)
        let tSkip = r.now
        var movedOn = false
        let failed = await r.wait(12) {
            if r.playing == 1 { movedOn = true }
            return r.session.stage == .recordFailed(.next)
        }
        check(failed != nil && !movedOn, "the rest waits for the camera; the next exercise never starts unfilmed by itself (given up \(String(format: "%.1f", r.now - tSkip)) s into a 5 s rest)")
        check(r.follow.state == .paused(0, resting: true) && r.choiceIDs == ["norecord", "retry"] && r.session.notice == tr("The camera did not start recording."),
              "the session pauses and says so: Try again, or Go on without filming")
        // Try again at once, while the late file is still on its way: the new file waits for the camera to be free.
        r.camera.startDelay = 0.4
        r.counts = []
        r.touch("retry")
        let tRetry = r.now
        check(r.session.stage == .arming(.next) && r.session.countdown == 3 && r.camera.files.count == 2, "Try again: the count; the camera is still busy with the late file")
        let next = await r.wait(8) { r.playing == 1 }
        check(next != nil && r.camera.refused == 0 && r.camera.files.count == 3,
              "the late file is ended, the new one asked for once the camera is free (\(String(format: "%.2f", r.now - tRetry)) s after Try again)")
        check(r.segments(1).last?.movement.count == 1 && r.camera.files[2].started.map { $0 < r.now } ?? false, "the next exercise begins in a confirmed file of its own")
        await r.sleep(0.8)
        await r.finish()
        let all = await r.wait(4) { r.store.registered.count == 2 }
        let statuses = r.session.record.attempts.flatMap(\.segments).map(\.status)
        check(all != nil && statuses.filter { $0 == .saved }.count == 2 && statuses.filter { $0 == .discarded }.count == 1,
              "two videos saved; the late file, holding no exercise, is removed (\(statuses.map(\.rawValue)))")
    }

    // MARK: the camera cannot start a file; going on without filming

    @MainActor static func cameraFails(_ exercises: [Exercise]) async {
        print("— the camera cannot start a file")
        let r = Run(exercises, continuous: true)
        r.camera.startFails = true
        await r.inPlace()
        let failed = await r.wait(8) { r.session.stage == .recordFailed(.start) }
        check(failed.map { $0 < 1.5 } ?? false && r.follow.state == .preparing(0) && r.choiceIDs == ["norecord", "retry"] && r.session.countdown == nil,
              "the first file fails: said at once, nothing moves; Try again, or Go on without filming")
        r.touch("retry")
        check(r.session.stage == .arming(.start) && r.session.countdown == 3, "Try again: the count")
        let again = await r.wait(4) { r.session.stage == .recordFailed(.start) }
        check(again != nil && r.follow.state == .preparing(0), "it fails again: said again, never a count without end")
        r.touch("norecord")
        check(r.playing == 0 && r.session.stage == .follow, "Go on without filming: the exercise begins, unfilmed")
        await r.sleep(0.8)
        r.follow.command(.skip, shown: r.follow.state)
        // The next exercise's file is tried all the same, during the rest.
        let asked = r.camera.files.count
        let failedNext = await r.wait(8) { r.session.stage == .recordFailed(.next) }
        check(failedNext != nil && r.camera.files.count == asked + 1 && r.follow.state == .paused(0, resting: true) && r.playing == nil,
              "the next exercise's file fails during the rest: the session pauses and asks, the exercise does not start by itself")
        r.camera.startFails = false
        r.touch("retry")
        let next = await r.wait(6) { r.playing == 1 }
        check(next != nil && r.segments(1).last?.movement.count == 1, "the camera works again: Try again, the count, and the next exercise is filmed")
        await r.sleep(0.6)
        await r.finish()
        let all = await r.wait(4) { r.store.registered.count == 1 }
        check(all != nil && r.session.saved == 1 && r.store.registered[0].exercise?.exerciseID == exercises[1].id, "one video saved: the one the camera could write")
    }

    // MARK: the longest file

    @MainActor static func longestFile(_ exercises: [Exercise]) async {
        print("— a file reaches its longest length while the exercise goes on")
        let r = Run(exercises, continuous: false)
        await r.inPlace()
        r.camera.fileLimit = 3.0
        r.touch("ready")
        let began = await r.wait(6) { r.playing == 0 }
        check(began != nil, "the exercise begins")
        r.camera.fileLimit = nil
        let split = await r.wait(4) { r.camera.files.first?.reachedMax == true }
        check(split != nil && r.playing == 0, "the first file ends at its longest length; the exercise goes on")
        let second = await r.wait(3) { r.segments(0).count == 2 && r.segments(0)[1].movement.count == 1 }
        check(second != nil && r.camera.refused == 0 && r.session.notice != tr("The camera did not start recording."),
              "the next file follows once the camera is free, with its own movement window (\(String(format: "%.2f", second ?? 0)) s later)")
        check((r.segments(0)[1].movement[0].position ?? 0) > 0.5, "…which knows where in the demonstrations it took up")
        await r.sleep(0.6)
        await r.finish()
        let all = await r.wait(4) { r.store.registered.count == 2 }
        check(all != nil && r.segments(0).map(\.status) == [.saved, .saved] && r.segments(0)[0].end == .split, "both parts are saved")
    }

    // MARK: ended during the count

    @MainActor static func endedDuringTheCountdown(_ exercises: [Exercise]) async {
        print("— ended from the phone during the count")
        let r = Run(exercises, continuous: false)
        let before = r.movFiles().count
        await r.inPlace()
        r.touch("ready")
        check(r.session.stage == .arming(.start) && r.camera.files.count == 1, "I'm ready: the count and the file")
        _ = await r.wait(2) { r.camera.files[0].started != nil }
        await r.sleep(0.3)
        check(r.movFiles().count == before, "the file is being written")
        await r.finish()
        let gone = await r.wait(3) { r.session.record.attempts.flatMap(\.segments).first?.status == .discarded }
        check(gone != nil && r.store.registered.isEmpty && r.movFiles().count == before && r.session.saved == 0,
              "a file in which no exercise began is removed: not saved, not in the album")
        check(r.playing == nil && r.follow.state == .canceled, "nothing moved")

        print("— ended from the phone before the camera has confirmed the file")
        let q = Run(exercises, continuous: false)
        q.camera.startDelay = 1.0
        await q.inPlace()
        q.touch("ready")
        await q.sleep(0.3)
        check(q.camera.files.count == 1 && q.camera.files[0].started == nil, "I'm ready: the file is on its way")
        await q.finish()
        let ended = await q.wait(4) { q.camera.files[0].finished != nil && q.session.record.attempts.flatMap(\.segments).first?.status == .discarded }
        check(ended != nil && q.store.registered.isEmpty && q.movFiles().count == before, "the file is ended as soon as it starts, and removed")
    }
}
