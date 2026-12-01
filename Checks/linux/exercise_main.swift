// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Follow Along and My routines, checked without iOS (Checks/linux/run.sh): the session's one timeline and its
// state machine (FollowAlong.swift), the routines' storage (ExerciseRoutines.swift) and the person's marks
// (ExerciseNotes in ExerciseLibrary.swift), and the Exercise screen's one prominent action (ExerciseLandingAction.swift).
import Foundation

private var passed = 0
private func check(_ ok: @autoclosure () -> Bool, _ what: String, file: StaticString = #file, line: UInt = #line) {
    guard ok() else { print("✗ \(what) (line \(line))"); exit(1) }
    passed += 1
    print("✓ \(what)")
}
private func near(_ a: Double?, _ b: Double, _ e: Double = 1e-9) -> Bool { a.map { abs($0 - b) < e } ?? false }

private struct LibraryFile: Decodable { let exercises: [Exercise] }

/// A JSON value written by hand in a check (a saved document as an earlier or a later version would write it).
private struct AnyCodable: Encodable {
    let value: Any
    init(_ value: Any) { self.value = value }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch value {
        case let v as Int: try c.encode(v)
        case let v as String: try c.encode(v)
        case let v as [[String: Any]]: try c.encode(v.map { $0.mapValues(AnyCodable.init) })
        case let v as [String: Any]: try c.encode(v.mapValues(AnyCodable.init))
        default: try c.encodeNil()
        }
    }
}

@main struct ExerciseHarness {
    @MainActor static func main() throws {
        timeline()
        transitions()
        continuous()
        commands()
        library()
        try routines()
        notes()
        framing()
        landing()
        today()
        try plans()
        coach()
        print("exercise: \(passed) checks passed")
    }

    // MARK: the coach (ExerciseCoach; FollowAlongEngine's coaching cues)

    static func coach() {
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MOVEWELL_ROOT"]! + "/MoveWell/Features/Exercise/Library/motions.json")
        let ids = Set(try! JSONDecoder().decode(LibraryFile.self, from: Data(contentsOf: url)).exercises.map(\.id))
        check(Set(ExerciseCoach.families.keys) == ids && ids.count == 50, "every exercise of the library has the coach's words, and no other ID has")
        check(Set(ExerciseCoach.families.values) == Set(ExerciseCoach.Family.allCases), "every family of words is used")
        check(ids.allSatisfy { ExerciseCoach.tips($0).count == FollowAlong.coachTips && ExerciseCoach.tips($0).allSatisfy { !$0.isEmpty } && ExerciseCoach.how($0)?.isEmpty == false },
              "each exercise has how it goes and its three reminders")
        check(Set(ExerciseCoach.Family.allCases.map(ExerciseCoach.how)).count == ExerciseCoach.Family.allCases.count
              && Set(ExerciseCoach.Family.allCases.map(ExerciseCoach.point)).count == ExerciseCoach.Family.allCases.count,
              "no two movements share their description or their main point")
        check(ExerciseCoach.how("deskbreak_chair_neck_turn") == ExerciseCoach.how("deskbreak_neck_rotation") && ExerciseCoach.tips("deskbreak_chair_twist").last == ExerciseCoach.comfort,
              "the seated and the standing form share their words; the last reminder is always to stay comfortable")
        check(ExerciseCoach.how("not_in_the_library") == nil && ExerciseCoach.tips("not_in_the_library").isEmpty, "an exercise the coach does not know: no words")
        let words = (ExerciseCoach.Family.allCases.flatMap { [ExerciseCoach.how($0), ExerciseCoach.point($0)] }
            + [ExerciseCoach.comfort] + [.neck, .lifting, .shoulders, .stretch, .trunk].map(ExerciseCoach.shared)).joined(separator: " ").lowercased()
        for banned in ["well done", "good job", "great", "perfect", "wrong", "harder", "push through", "no pain", "reps", "repetition", "faster", "as far as you can"] {
            check(!words.contains(banned), "the coach never says “\(banned)”")
        }
        // The engine: a reminder near the start of a demonstration, not the first or the last, with a pause before it.
        func engine(_ cycleSeconds: Double, _ cycles: Int, coaching: Bool = true) -> FollowAlongEngine {
            var e = FollowAlongEngine(items: [FollowAlongItem(exerciseID: "a", cycleSeconds: cycleSeconds, cycles: cycles, restSeconds: 10),
                                              FollowAlongItem(exerciseID: "b", cycleSeconds: cycleSeconds, cycles: cycles, restSeconds: 0)], coaching: coaching)
            _ = e.begin(now: 90)
            _ = e.start(now: 100)
            return e
        }
        var e = engine(6, 12)
        check(e.coaching && e.tick(now: 100.2).isEmpty && e.tick(now: 106.1).isEmpty, "nothing more in the first demonstration, nor 6 s after Begin (too soon)")
        check(e.tick(now: 112.1) == [.say(.coach(0, 0))], "the first reminder at the start of the third demonstration (12 s after Begin)")
        check(e.tick(now: 112.4).isEmpty && e.tick(now: 118.1).isEmpty, "one reminder a demonstration, and not 6 s after the last")
        check(e.tick(now: 124.1) == [.say(.coach(0, 1))] && e.tick(now: 130.1).isEmpty && e.tick(now: 136.1) == [.say(.coach(0, 2))], "the second and the third, each after a pause")
        var said: [FollowAlongEffect] = []
        for t in stride(from: 136.5, through: 166.5, by: 0.25) { said += e.tick(now: t) }
        check(said == [.say(.lastDemonstration(0))], "three reminders an exercise, then only the last demonstration's cue")
        var late = engine(6, 12)
        check(late.tick(now: 115.0).isEmpty && late.tick(now: 118.2) == [.say(.coach(0, 0))], "not begun late in a demonstration: it waits for the start of the next one")
        var short = engine(2, 10)
        said = []
        for t in stride(from: 100.25, through: 119.9, by: 0.25) { said += short.tick(now: t) }
        check(said == [.say(.coach(0, 0)), .say(.lastDemonstration(0))], "quick movements: still a pause of nine seconds between two things said, and none in the last demonstration")
        var few = engine(6, 2)
        said = []
        for t in stride(from: 100.25, through: 111.9, by: 0.25) { said += few.tick(now: t) }
        check(said == [.say(.lastDemonstration(0))], "two demonstrations: no room for a reminder")
        var paused = engine(6, 12)
        _ = paused.pause(now: 111)
        check(paused.tick(now: 130).isEmpty, "paused: the coach is silent")
        _ = paused.resume(now: 200)
        check(paused.tick(now: 201.2) == [.say(.coach(0, 0))], "resumed: the reminder comes with the next demonstration")
        var off = engine(6, 12, coaching: false)
        said = []
        for t in stride(from: 100.25, through: 171.9, by: 0.25) { said += off.tick(now: t) }
        check(said == [.say(.lastDemonstration(0))] && !FollowAlongEngine(items: []).coaching, "coaching off (and unless asked): no reminders")
        // The next exercise starts its reminders afresh.
        var two = engine(6, 4)
        said = []
        for t in stride(from: 100.25, through: 124.5, by: 0.25) { said += two.tick(now: t) }
        check(said.contains(.say(.coach(0, 0))) && two.state == .resting(0), "the first exercise had its reminder and ended in a rest")
        _ = two.next(now: 130)
        _ = two.start(now: 131)
        said = []
        for t in stride(from: 131.25, through: 150, by: 0.25) { said += two.tick(now: t) }
        check(said.first == .say(.coach(1, 0)), "the next exercise's reminders start from its first")
    }

    // MARK: buttons pressed for the state they showed (FollowAlongEngine.perform; the remote and the phone's screen)

    static func commands() {
        let items = [FollowAlongItem(exerciseID: "a", cycleSeconds: 2, cycles: 2, restSeconds: 10),
                     FollowAlongItem(exerciseID: "b", cycleSeconds: 2, cycles: 2, restSeconds: 10),
                     FollowAlongItem(exerciseID: "c", cycleSeconds: 2, cycles: 2, restSeconds: 0)]
        var e = FollowAlongEngine(items: items)
        _ = e.begin(now: 0)
        // Skip pressed twice on the same "Get ready" screen: one skip.
        let shown = e.state
        check(e.perform(.skip, shown: shown, now: 1) != nil && e.state == .preparing(1), "Skip moves on once")
        check(e.perform(.skip, shown: shown, now: 1.1) == nil && e.state == .preparing(1), "the second tap of a double tap does nothing")
        // Begin, then the rest; Next twice: the second Next would have been Begin on the new screen — it is refused.
        check(e.perform(.start, shown: .preparing(1), now: 2) == [.stopSpeech, .say(.begin(1))], "Begin from Get ready")
        _ = e.tick(now: 6.1)
        check(e.state == .resting(1), "the demonstrations end in the rest")
        check(e.perform(.next, shown: .resting(1), now: 7) != nil && e.state == .preparing(2), "Next ends the rest")
        check(e.perform(.next, shown: .resting(1), now: 7.1) == nil && e.state == .preparing(2), "a second Next is refused")
        check(e.perform(.start, shown: .resting(1), now: 7.2) == nil && e.state == .preparing(2),
              "Begin pressed on an out-of-date screen does not start the next exercise")
        // Commands that do not apply in the state they name.
        check(e.perform(.resume, shown: .preparing(2), now: 8) == nil, "Resume in Get ready does nothing")
        check(e.perform(.next, shown: .preparing(2), now: 8) == nil, "Next in Get ready does nothing")
        check(e.perform(.extendRest, shown: .preparing(2), now: 8) == nil, "+30 s outside a rest does nothing")
        // Stopping always works, whatever the screen showed.
        check(e.perform(.start, shown: .preparing(2), now: 9) != nil && e.state == .playing(2), "Begin")
        check(e.perform(.pause, shown: .preparing(2), now: 10) == [.stopSpeech] && e.state == .paused(2, resting: false),
              "Pause from an out-of-date screen still pauses")
        check(e.perform(.pause, shown: .paused(2, resting: false), now: 10.5) == nil, "Pause while paused does nothing")
        check(e.perform(.resume, shown: .paused(2, resting: false), now: 11) != nil && e.state == .playing(2), "Resume")
        check(e.perform(.end, shown: .idle, now: 12) == [.stopSpeech] && e.state == .canceled, "End from any screen ends")
        check(e.perform(.end, shown: .canceled, now: 13) == nil && e.perform(.pause, shown: .canceled, now: 13) == nil,
              "nothing after the end")
        // +30 s during a rest, from the rest's screen only.
        var r = FollowAlongEngine(items: items)
        _ = r.begin(now: 0)
        _ = r.perform(.start, shown: .preparing(0), now: 0)
        _ = r.tick(now: 4.1)
        check(r.state == .resting(0) && near(r.restRemaining(at: 4.1), 10, 1e-6), "a 10 s rest")
        check(r.perform(.extendRest, shown: .resting(0), now: 5) == [] && near(r.restRemaining(at: 5), 39.1, 1e-6), "+30 s rest")
        check(r.perform(.extendRest, shown: .preparing(0), now: 5) == nil, "+30 s from an out-of-date screen does nothing")
    }

    // MARK: the timeline

    static func timeline() {
        let items = [FollowAlongItem(exerciseID: "a", cycleSeconds: 2, cycles: 2, restSeconds: 10),
                     FollowAlongItem(exerciseID: "b", cycleSeconds: 2, cycles: 3, restSeconds: 10)]
        var e = FollowAlongEngine(items: items)
        check(e.state == .idle && e.figure(at: 0) == nil, "idle: nothing plays, no figure")
        check(e.start(now: 0).isEmpty && e.state == .idle, "Start does nothing before the setup is done")
        check(e.begin(now: 0) == [.stopSpeech, .say(.getReady(0))] && e.state == .preparing(0), "setup done: Get ready for the first exercise")
        check(e.tick(now: 30).isEmpty && e.state == .preparing(0), "Get ready waits for the person, however long")
        check(e.figure(at: 30) == FollowAlongFigure(exerciseID: "a", playing: false, rate: 1, position: 0, since: 0, cycleSeconds: 2),
              "Get ready: the figure stands still at the start")
        check(e.start(now: 100) == [.stopSpeech, .say(.begin(0))] && e.state == .playing(0), "Start: movement begins")
        check(e.demonstration(at: 101) == 1 && e.tick(now: 101).isEmpty, "first demonstration, no cue")
        check(e.figure(at: 101) == FollowAlongFigure(exerciseID: "a", playing: true, rate: 1, position: 0, since: 100, cycleSeconds: 2),
              "the figure plays from the start of the demonstration")
        check(e.tick(now: 102.1) == [.say(.lastDemonstration(0))] && e.demonstration(at: 102.1) == 2, "the last demonstration is announced once")
        check(e.tick(now: 102.5).isEmpty, "…and only once")
        check(e.figure(at: 102.5)?.since == 102 && e.figure(at: 102.5)?.position == 0, "each demonstration resynchronises the figure at its start")
        check(near(e.figure(at: 102.5)?.position(at: 102.5), 0.5), "the figure's place on the shared clock")
        check(e.tick(now: 104.05) == [.stopSpeech, .say(.rest(next: 1))] && e.state == .resting(0), "after the last demonstration: rest, naming the next exercise")
        check(e.outcomes[0].finished && e.outcomes[0].demonstrationsPlayed == 2 && near(e.outcomes[0].playedSeconds, 4),
              "the exercise played to its end, timed to the end of the animation, not the tick")
        check(e.figure(at: 105)?.exerciseID == "b" && e.figure(at: 105)?.playing == false, "the rest shows the next exercise, still")
        check(near(e.restRemaining(at: 105), 9.05), "rest left")
        check(e.pause(now: 106) == [.stopSpeech] && e.state == .paused(0, resting: true), "pause during the rest")
        e.extendRest(now: 107)
        check(near(e.restRemaining(at: 500), 38.05), "paused rest does not run down; +30 s adds to it")
        check(e.resume(now: 600).isEmpty && e.state == .resting(0) && near(e.restRemaining(at: 600), 38.05), "resume: the rest goes on, silently")
        check(e.next(now: 601) == [.stopSpeech, .say(.getReady(1))] && e.state == .preparing(1), "Next during the rest: Get ready for the next one")
        check(e.start(now: 700).count == 2 && e.state == .playing(1), "Start the second exercise")
        e.setPace(.slower, now: 701)
        check(near(e.position(at: 702), 1.7) && e.figure(at: 702)?.rate == 0.7, "slower pace from now on, the figure keeps its place")
        check(e.interrupt(now: 702) == [.stopSpeech] && e.state == .paused(1, resting: false), "an interruption pauses and silences")
        check(e.tick(now: 900).isEmpty && near(e.position(at: 900), 1.7) && e.figure(at: 900)?.playing == false, "nothing moves while paused")
        check(e.demonstration(at: 900) == 1, "paused in the first demonstration")
        check(e.resume(now: 1000).isEmpty && near(e.position(at: 1001), 2.4), "resume from the same place, at the chosen pace")
        check(e.end(now: 1001) == [.stopSpeech] && e.state == .canceled, "End: the session stops")
        check(e.outcomes[1].started && !e.outcomes[1].finished && !e.outcomes[1].skipped && e.outcomes[1].demonstrationsPlayed == 1,
              "the interrupted exercise is not finished")
        check(near(e.outcomes[1].playedSeconds, 3) && near(e.playingSeconds, 7), "play time counts the animation playing only (no pauses, no rest)")
        check(e.endedEarly && e.figure(at: 1002) == nil, "ended early; no figure after the end")
        check(e.start(now: 1003).isEmpty && e.resume(now: 1003).isEmpty && e.tick(now: 1003).isEmpty && e.state == .canceled, "nothing restarts after the end")
        // The summary's tiles: only what played, from the engine.
        let r = ExerciseResults(e)
        check(r == ExerciseResults(playedSeconds: e.playingSeconds, finished: 1, total: 2, endedEarly: true), "results: one of two played to its end, ended early")
        check(r.playedTime.number == "7" && r.title == "Ended early" && ExerciseResults(playedSeconds: 1, finished: 1, total: 1, endedEarly: false).title == "All done", "under a minute: seconds; the headline says ended early")
        check(ExerciseResults(playedSeconds: 749, finished: 5, total: 5, endedEarly: false).playedTime.number == "12"
              && ExerciseResults(playedSeconds: 89, finished: 1, total: 1, endedEarly: false).playedTime.number == "1",
              "a minute or more: whole minutes, rounded")
    }

    // MARK: a continuous session (several exercises in a row; the person's choice in the setup)

    static func continuous() {
        let items = [FollowAlongItem(exerciseID: "a", cycleSeconds: 2, cycles: 2, restSeconds: 20),
                     FollowAlongItem(exerciseID: "b", cycleSeconds: 2, cycles: 1, restSeconds: 0),
                     FollowAlongItem(exerciseID: "c", cycleSeconds: 2, cycles: 1, restSeconds: 20)]
        var e = FollowAlongEngine(items: items, continuous: true)
        check(e.continuous && !FollowAlongEngine(items: items).continuous, "continuous only when asked for")
        _ = e.begin(now: 0)
        check(e.tick(now: 60).isEmpty && e.state == .preparing(0), "continuous: the first exercise still waits for Start, however long")
        _ = e.start(now: 100)
        _ = e.tick(now: 102.1)
        check(e.tick(now: 104.1) == [.stopSpeech, .say(.rest(next: 1))] && e.state == .resting(0) && near(e.restRemaining(at: 104.1), 20, 1e-6),
              "continuous: after the exercise, its rest (20 s), naming the next")
        check(e.tick(now: 110).isEmpty && e.state == .resting(0), "the rest runs down, nothing said")
        check(e.figure(at: 110)?.exerciseID == "b" && e.figure(at: 110)?.playing == false, "the rest shows the next exercise, still")
        check(e.tick(now: 121.2) == [.say(.startingSoon(1))], "three seconds before the end: get ready, once")
        check(e.tick(now: 122).isEmpty, "…only once")
        check(e.tick(now: 124.2) == [.stopSpeech, .say(.begin(1))] && e.state == .playing(1) && e.outcomes[1].started,
              "continuous: the rest ends in the next exercise itself")
        check(e.figure(at: 124.7)?.playing == true && near(e.position(at: 124.7), 0.5), "it plays from its start, on the session's clock")
        // No rest set for this one: still a short lead before the next starts.
        check(e.tick(now: 126.3) == [.stopSpeech, .say(.rest(next: 2))] && near(e.restRemaining(at: 126.3), Double(FollowAlong.minLead), 1e-6),
              "continuous: no rest set, a five-second lead all the same")
        // +30 s near the end: the lead is announced again when it comes.
        _ = e.tick(now: 128.5)                                  // "get ready" said (2.8 s left)
        e.extendRest(now: 129)
        check(near(e.restRemaining(at: 129), 32.3, 1e-6) && e.tick(now: 130).isEmpty, "+30 s: more rest, the start is put off")
        check(e.tick(now: 158.5) == [.say(.startingSoon(2))], "get ready is said again before the new end")
        // Pause during the rest: nothing starts by itself; Resume goes on with the rest.
        check(e.pause(now: 159) == [.stopSpeech] && e.state == .paused(1, resting: true), "pause during a continuous rest")
        check(e.tick(now: 500).isEmpty && e.state == .paused(1, resting: true), "paused: the next exercise never starts by itself")
        check(e.resume(now: 600).isEmpty && e.state == .resting(1) && near(e.restRemaining(at: 600), 2.3, 1e-6), "resume: the rest goes on")
        check(e.tick(now: 602.4) == [.stopSpeech, .say(.begin(2))] && e.state == .playing(2), "…and then the last exercise")
        check(e.tick(now: 604.5) == [.stopSpeech, .say(.finished)] && e.state == .completed, "the last exercise ends the session (no rest after it)")
        check(e.outcomes.allSatisfy(\.finished) && near(e.playingSeconds, 8), "all three played; the play time excludes the rests")

        // Start now (the rest's Next) and Skip.
        var s = FollowAlongEngine(items: items, continuous: true)
        _ = s.begin(now: 0); _ = s.start(now: 0)
        _ = s.tick(now: 2.1); _ = s.tick(now: 4.1)
        check(s.perform(.next, shown: .resting(0), now: 6) == [.stopSpeech, .say(.begin(1))] && s.state == .playing(1),
              "continuous: Start now during the rest begins the next exercise at once")
        check(s.perform(.next, shown: .resting(0), now: 6.1) == nil && s.state == .playing(1), "a second press does nothing")
        check(s.perform(.skip, shown: .playing(1), now: 7) == [.stopSpeech, .say(.rest(next: 2))] && s.state == .resting(1)
              && near(s.restRemaining(at: 7), Double(FollowAlong.minLead), 1e-6) && s.outcomes[1].skipped,
              "continuous: Skip leaves the exercise for the short lead before the next")
        check(s.perform(.skip, shown: .resting(1), now: 8) == [.stopSpeech, .say(.begin(2))] && s.state == .playing(2),
              "continuous: Skip during the rest begins the next")
        check(s.perform(.skip, shown: .playing(2), now: 9) == [.stopSpeech, .say(.finished)] && s.state == .completed,
              "Skip on the last exercise ends the session")
        // Skipping the first exercise before it began: the lead, then the second by itself.
        var f = FollowAlongEngine(items: items, continuous: true)
        _ = f.begin(now: 0)
        check(f.perform(.skip, shown: .preparing(0), now: 1) != nil && f.state == .resting(0) && !f.outcomes[0].started && f.outcomes[0].skipped,
              "continuous: the first exercise skipped: the lead before the second")
        // Paused during a rest: Next from the pause starts the next exercise (the person's press).
        _ = f.pause(now: 2)
        check(f.perform(.next, shown: .paused(0, resting: true), now: 3) == [.stopSpeech, .say(.begin(1))] && f.state == .playing(1),
              "continuous: Next from a paused rest")
        // An interruption during a continuous rest pauses, and nothing resumes by itself.
        var i = FollowAlongEngine(items: items, continuous: true)
        _ = i.begin(now: 0); _ = i.start(now: 0); _ = i.tick(now: 2.1); _ = i.tick(now: 4.1)
        check(i.interrupt(now: 5) == [.stopSpeech] && i.state == .paused(0, resting: true) && i.tick(now: 100).isEmpty,
              "continuous: an interruption during the rest pauses it")
        // The recorded exercise's hold and "Start now" by hand.
        var h = FollowAlongEngine(items: items, continuous: true)
        _ = h.begin(now: 0); _ = h.start(now: 0); _ = h.tick(now: 2.1); _ = h.tick(now: 4.1)
        h.shortenRest(to: 3, now: 5)
        check(near(h.restRemaining(at: 5), 3, 1e-6), "the rest runs down from three seconds (Start now by hand)")
        h.shortenRest(to: 10, now: 6)
        check(near(h.restRemaining(at: 6), 2, 1e-6), "…it is never made longer that way")
        check(h.tick(now: 6.5) == [.say(.startingSoon(1))], "get ready is said in the shortened rest too")
        h.holdRest(atLeast: 0.75, now: 7.9)
        check(near(h.restRemaining(at: 7.9), 0.75, 1e-6) && h.tick(now: 8.2).isEmpty && h.state == .resting(0),
              "the rest waits while the camera has not confirmed the next video")
        check(h.tick(now: 8.7) == [.stopSpeech, .say(.begin(1))], "…and ends in the next exercise once it is not held")
        h.holdRest(atLeast: 5, now: 9); h.shortenRest(to: 1, now: 9)
        check(h.state == .playing(1), "holding or shortening outside a rest changes nothing")
    }

    static func transitions() {
        // A rest that runs out ends in Get ready, never in movement.
        var e = FollowAlongEngine(items: [FollowAlongItem(exerciseID: "a", cycleSeconds: 1, cycles: 1, restSeconds: 5),
                                          FollowAlongItem(exerciseID: "b", cycleSeconds: 1, cycles: 1)])
        _ = e.begin(now: 0); _ = e.start(now: 0)
        check(e.tick(now: 0.5).isEmpty, "one demonstration: no last-demonstration cue")
        _ = e.tick(now: 1.0)
        check(e.state == .resting(0), "rest after the first")
        check(e.tick(now: 6.1) == [.stopSpeech, .say(.getReady(1))] && e.state == .preparing(1), "the rest ends in Get ready, not in movement")
        _ = e.start(now: 10)
        check(e.tick(now: 11.2) == [.stopSpeech, .say(.finished)] && e.state == .completed && !e.endedEarly, "the last exercise ends the session")
        check(e.outcomes.allSatisfy(\.finished), "both finished")

        // No rest set: straight to the next Get ready.
        var n = FollowAlongEngine(items: [FollowAlongItem(exerciseID: "a", cycleSeconds: 1, cycles: 1, restSeconds: 0),
                                          FollowAlongItem(exerciseID: "b", cycleSeconds: 1, cycles: 1)])
        _ = n.begin(now: 0); _ = n.start(now: 0)
        check(n.tick(now: 1.01) == [.stopSpeech, .say(.getReady(1))] && n.state == .preparing(1), "no rest: Get ready for the next")

        // Skip
        var s = FollowAlongEngine(items: [FollowAlongItem(exerciseID: "a", cycleSeconds: 2, cycles: 2, restSeconds: 20),
                                          FollowAlongItem(exerciseID: "b", cycleSeconds: 2, cycles: 2),
                                          FollowAlongItem(exerciseID: "c", cycleSeconds: 2, cycles: 2)])
        _ = s.begin(now: 0)
        check(s.skip(now: 1) == [.stopSpeech, .say(.getReady(1))] && s.state == .preparing(1), "Skip before starting: on to the next, no rest")
        check(s.outcomes[0].skipped && !s.outcomes[0].started, "skipped, never started")
        _ = s.start(now: 2)
        _ = s.tick(now: 4.5)
        check(s.skip(now: 4.5).count == 2 && s.state == .preparing(2), "Skip while playing")
        check(s.outcomes[1].skipped && s.outcomes[1].demonstrationsPlayed == 1 && near(s.outcomes[1].playedSeconds, 2.5), "skipped after one demonstration")
        check(s.pause(now: 5).isEmpty && s.state == .preparing(2), "nothing to pause in Get ready")
        check(s.interrupt(now: 5) == [.stopSpeech] && s.state == .preparing(2), "an interruption in Get ready only silences")
        check(s.skip(now: 6) == [.stopSpeech, .say(.finished)] && s.state == .completed, "skipping the last ends the session")
        check(!s.outcomes[2].finished && s.outcomes[2].skipped, "the skipped exercises are not finished")
        check(s.outcomes.filter(\.finished).isEmpty, "nothing counts as finished that did not play to its end")

        // Limits and estimates
        let clamped = FollowAlongItem(exerciseID: "x", cycleSeconds: 0, cycles: 99, restSeconds: -5)
        check(clamped.cycles == FollowAlong.maxCycles && clamped.restSeconds == 0 && clamped.cycleSeconds > 0, "item limits")
        check(FollowAlongItem(exerciseID: "x", cycleSeconds: 2, cycles: 0).cycles == 1, "at least one demonstration")
        let est = FollowAlong.estimate([FollowAlongItem(exerciseID: "a", cycleSeconds: 2, cycles: 3, restSeconds: 30),
                                        FollowAlongItem(exerciseID: "b", cycleSeconds: 4, cycles: 2, restSeconds: 30)], pace: .slower)
        check(near(est.movement, 20) && near(est.rest, 30), "estimate: movement at the pace, rest between exercises only")
        var r = FollowAlongEngine(items: [FollowAlongItem(exerciseID: "a", cycleSeconds: 2, cycles: 2, restSeconds: 20),
                                          FollowAlongItem(exerciseID: "b", cycleSeconds: 2, cycles: 2)])
        _ = r.begin(now: 0); _ = r.start(now: 0); _ = r.tick(now: 4)
        r.extendRest(now: 5)
        r.extendRest(by: 10_000, now: 5)
        check(near(r.restRemaining(at: 5), Double(FollowAlong.maxRestSeconds)), "rest is capped at ten minutes")
        let f = FollowAlongFigure(exerciseID: "a", playing: true, rate: 1, position: 1.5, since: 10, cycleSeconds: 2)
        check(near(f.position(at: 11), 0.5), "the figure wraps at the end of a demonstration")
        check(FollowAlongEngine(items: []).state == .idle, "an empty session")
        var empty = FollowAlongEngine(items: [])
        check(empty.begin(now: 0).isEmpty && empty.state == .completed, "an empty session completes at once")
    }

    // MARK: the library file

    static func library() {
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MOVEWELL_ROOT"]! + "/MoveWell/Features/Exercise/Library/motions.json")
        let lib = try! JSONDecoder().decode(LibraryFile.self, from: Data(contentsOf: url)).exercises
        check(lib.count == 50 && Set(lib.map(\.id)).count == 50, "motions.json: 50 exercises, unique IDs")
        check(lib.allSatisfy { $0.durationSeconds > 0 && $0.position != nil && $0.area != nil }, "every exercise has a length, a position and an area")
        let byID = Dictionary(uniqueKeysWithValues: lib.map { ($0.id, $0.durationSeconds) })
        let routine = ExerciseRoutine(name: "R", steps: [RoutineStep(exerciseID: "deskbreak_chair_neck_turn", cycles: 2),
                                                        RoutineStep(exerciseID: "gone_from_the_library"),
                                                        RoutineStep(exerciseID: "deskbreak_chair_shoulder_rolls", cycles: 4)], restSeconds: 15)
        let items = routine.items { byID[$0] }
        check(items.map(\.exerciseID) == ["deskbreak_chair_neck_turn", "deskbreak_chair_shoulder_rolls"], "an exercise no longer in the library is left out when playing")
        check(items[0].cycleSeconds == 6 && items[0].cycles == 2 && items[0].restSeconds == 15, "the routine's cycles and rest, the library's length")
    }

    // MARK: routines on the device

    @MainActor static func routines() throws {
        let suite = "movewell.check.routines"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        let store = ExerciseRoutines(defaults: d)
        check(store.routines.isEmpty, "no routines at first")
        let a = store.create(name: "  ", exerciseIDs: ["x", "y"])
        check(a.name == tr("My routine") && a.steps.map(\.exerciseID) == ["x", "y"] && a.steps.allSatisfy { $0.cycles == ExerciseRoutine.defaultCycles },
              "a new routine: a name is given, the default demonstrations")
        let b = store.create(name: "Morning")
        check(store.routines.map(\.name) == ["Morning", tr("My routine")] && store.suggestedName() == tr("My routine %lld", 2), "newest first; the next free name")
        var edited = store.routine(a.id)!
        edited.steps.swapAt(0, 1)
        edited.steps[0].cycles = 5
        edited.pace = .slower
        edited.restSeconds = 45
        edited.name = "Evening"
        store.update(edited)
        let c = store.duplicate(a.id)!
        check(c.id != a.id && Set(c.steps.map(\.id)).isDisjoint(with: Set(edited.steps.map(\.id))) && c.steps.map(\.exerciseID) == ["y", "x"] && c.pace == .slower && c.restSeconds == 45,
              "duplicate: the same list with new IDs")
        check(store.routines.map(\.id) == [b.id, a.id, c.id], "the copy sits below the original")
        store.delete(b.id)
        // Read back as after a relaunch.
        let again = ExerciseRoutines(defaults: d)
        check(again.routines.map(\.id) == [a.id, c.id] && again.routine(a.id)?.name == "Evening" && again.routine(a.id)?.steps.first?.cycles == 5,
              "routines survive a relaunch")
        // Forward and backward compatible: missing fields take defaults, unknown ones are ignored.
        let old = #"{"version":1,"routines":[{"id":"7D3B6E0A-3C3B-4C55-9B7E-0E0E3E0E3E0E","name":"Old","steps":[{"exercise":"x"}],"later_field":true}]}"#
        d.set(Data(old.utf8), forKey: ExerciseRoutines.key)
        let read = ExerciseRoutines(defaults: d)
        check(read.routines.count == 1 && read.routines[0].steps[0].cycles == ExerciseRoutine.defaultCycles && read.routines[0].restSeconds == ExerciseRoutine.defaultRestSeconds
              && read.routines[0].pace == .normal, "older or newer documents are read with defaults")
        // Unreadable: kept aside, never overwritten.
        let junk = Data("not json".utf8)
        d.set(junk, forKey: ExerciseRoutines.key)
        let fresh = ExerciseRoutines(defaults: d)
        check(fresh.routines.isEmpty && d.data(forKey: ExerciseRoutines.unreadableKey) == junk, "an unreadable list is kept aside")
        fresh.create(name: "New")
        check(d.data(forKey: ExerciseRoutines.unreadableKey) == junk, "…and stays kept after a new list is saved")
        check(ExerciseRoutine.id(fromTag: c.tag) == c.id && ExerciseRoutine.id(fromTag: "deskbreak_neck_nod") == nil, "list tags tell routines from exercises")
        let longName = ExerciseRoutine(name: "N", steps: [RoutineStep(exerciseID: "x", cycles: 0), RoutineStep(exerciseID: "y", cycles: 500)], restSeconds: 9999)
        check(longName.steps.map(\.cycles) == [1, FollowAlong.maxCycles] && longName.restSeconds == FollowAlong.maxRestSeconds, "routine limits")
        d.removePersistentDomain(forName: suite)
    }

    // MARK: the person's marks

    @MainActor static func notes() {
        let suite = "movewell.check.notes"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        // Marks saved by the previous version: read as they are, never rewritten by this one.
        let today = ExerciseNotes.dayKey(Date())
        d.set(["deskbreak_neck_nod"], forKey: ExerciseNotes.favouritesKey)
        d.set([today + "|deskbreak_neck_nod"], forKey: ExerciseNotes.doneKey)
        let n = ExerciseNotes(defaults: d)
        check(n.isFavourite("deskbreak_neck_nod") && n.isDone("deskbreak_neck_nod"), "earlier favourites and done marks are kept")
        n.markDone(["deskbreak_neck_nod", "deskbreak_chin_tuck"])
        check(n.isDone("deskbreak_neck_nod") && n.isDone("deskbreak_chin_tuck"), "Mark as done today adds, and never un-marks")
        check(Set(d.stringArray(forKey: ExerciseNotes.doneKey) ?? []) == [today + "|deskbreak_neck_nod", today + "|deskbreak_chin_tuck"], "same storage format as before")
        n.markDone([])
        check(n.week().filter(\.done).count == 1, "one day with exercise this week")
        check(n.stampedDaysThisWeek() == 1, "the summary's tile: days stamped this week")
        d.removePersistentDomain(forName: suite)
        stampCard()
    }

    // MARK: the stamp card (Features/Exercise/ExerciseStamps.swift)

    /// What the camera needs to see: seated neck and upper-body exercises only the upper body (a table is fine).
    static func framing() {
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MOVEWELL_ROOT"]! + "/MoveWell/Features/Exercise/Library/motions.json")
        let all = try! JSONDecoder().decode(LibraryFile.self, from: Data(contentsOf: url)).exercises
        let upper = all.filter { $0.framing == .upperBody }
        check(upper.count == 21 && upper.allSatisfy { $0.mode == "seated" && $0.category != "trunk" },
              "21 seated neck and upper-body exercises need only the upper body in the picture")
        check(all.filter { $0.mode == "standing" }.allSatisfy { $0.framing == .wholeBody }
              && all.filter { $0.category == "trunk" }.allSatisfy { $0.framing == .wholeBody },
              "standing and trunk exercises: the whole body")
        check(ExerciseFraming.of(upper) == .upperBody && ExerciseFraming.of(upper + [all.first { $0.mode == "standing" }!]) == .wholeBody
              && ExerciseFraming.of([]) == .wholeBody, "a session: upper body only when every exercise is")
    }

    @MainActor static func stampCard() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 2                                                  // Monday first
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 10))! }
        let today = day(2026, 11, 27)
        let done: Set<String> = ["2026-11-27|deskbreak_neck_nod", "2026-11-27|deskbreak_front_raise", "2026-11-04|deskbreak_neck_nod",
                                 "2026-10-02|deskbreak_neck_nod", "2026-09-10|deskbreak_neck_nod", "bad-mark"]
        let nov = ExerciseStampMonth.make(done: done, containing: today, today: today, calendar: cal)
        check(nov.days.count == 30 && nov.days.first?.day == 1 && nov.leading == 6, "November 2026: 30 days, the 1st a Sunday after six empty cells (Monday first)")
        check(nov.stampedDays == 2 && nov.days[26].exercises == ["deskbreak_front_raise", "deskbreak_neck_nod"] && nov.days[26].isToday,
              "today's stamp holds the exercises marked today; a malformed mark is ignored")
        check(nov.days[27].isFuture && !nov.days[27].stamped && !nov.days[26].isFuture, "days after today are in the future, never stamped")
        check(nov.hasEarlier && !nov.hasLater, "this month: an earlier month can be opened, no later one")
        check(nov.weekdays.count == 7, "seven weekday names, in the region's order")
        let oct = ExerciseStampMonth.make(done: done, containing: day(2026, 10, 15), today: today, calendar: cal)
        check(oct.stampedDays == 1 && oct.hasLater && oct.hasEarlier, "October: its own stamps; a later month to go back to")
        let sep = ExerciseStampMonth.make(done: done, containing: day(2026, 9, 15), today: today, calendar: cal)
        check(!sep.hasEarlier && sep.days[0].beforeKept && !sep.days[29].beforeKept,
              "the marks are kept 60 days: no month before the oldest; days before it say nothing is known")
        check(ExerciseStampMonth.make(done: done, containing: today, today: today, calendar: cal, keepDays: ExerciseNotes.keepDays) == nov,
              "the marks' own keeping period (60 days)")
        check(ExerciseStampMonth.tilt("2026-11-27") == ExerciseStampMonth.tilt("2026-11-27")
              && (-9...7).contains(ExerciseStampMonth.tilt("2026-11-27")), "a day's stamp has the same small tilt every time")
        var sunday = cal
        sunday.firstWeekday = 1
        check(ExerciseStampMonth.make(done: done, containing: today, today: today, calendar: sunday).leading == 0, "Sunday first: November starts in the first cell")
    }

    // MARK: the Exercise screen's one prominent action (UX roadmap 1.1; regression matrix "Landing action")

    // MARK: weekly plans

    @MainActor static func plans() throws {
        // The sample plans: every exercise is in the library; their IDs are the same each time.
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MOVEWELL_ROOT"]! + "/MoveWell/Features/Exercise/Library/motions.json")
        let lib = try JSONDecoder().decode(LibraryFile.self, from: Data(contentsOf: url)).exercises
        let byID = Dictionary(uniqueKeysWithValues: lib.map { ($0.id, $0) })
        let samples = ExercisePlanCatalog.samples
        check(samples.count == 4 && Set(samples.map(\.id)).count == 4 && samples.allSatisfy { $0.sample && $0.id.hasPrefix("sample.") },
              "four sample plans, with fixed IDs")
        check(samples.allSatisfy { p in p.sessions.count >= 3 && p.sessions.allSatisfy { s in s.steps.count >= 4 && s.steps.allSatisfy { byID[$0.exerciseID] != nil } } },
              "every sample session has exercises, all of them in the library")
        check(samples == ExercisePlanCatalog.samples, "the samples are the same values each time they are read (stable IDs)")
        for p in samples where p.id.contains("seated") {
            check(p.sessions.allSatisfy { $0.steps.allSatisfy { byID[$0.exerciseID]?.position == .seated } }, "\(p.id): seated exercises only")
        }
        check(samples.first { $0.id == "sample.standing-shoulders" }!.sessions.allSatisfy { $0.steps.allSatisfy { byID[$0.exerciseID]?.position == .standing } },
              "the standing sample: standing exercises only")
        let first = samples[0]
        let items = first.items(0) { byID[$0]?.durationSeconds }
        check(items.count == first.sessions[0].steps.count && items.allSatisfy { $0.restSeconds == ExercisePlan.defaultRestSeconds && $0.cycles == ExerciseRoutine.defaultCycles },
              "a session plays its steps with the plan's rest and the default demonstrations")
        check(first.items(99) { byID[$0]?.durationSeconds }.isEmpty && first.items(0) { _ in nil }.isEmpty, "no such session, or nothing left in the library: nothing plays")

        // The week: stamps count once a session, this week only; the next is the first not stamped, in order.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 2                                        // Monday
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 10))! }
        let wed = day(2026, 11, 25)                                 // a Wednesday; its week: Mon 23 … Sun 29
        func mark(_ s: Int, _ d: Date, _ plan: String = first.id) -> PlanMark { PlanMark(planID: plan, session: s, day: ExerciseNotes.dayKey(d, calendar: cal)) }
        var w = ExercisePlans.week(of: first, marks: [], now: wed, calendar: cal)
        check(w == PlanWeek(total: 3, done: [], next: 0, lastWeek: 0) && !w.complete, "a new week: session 1 comes first")
        w = ExercisePlans.week(of: first, marks: [mark(0, day(2026, 11, 23)), mark(0, day(2026, 11, 24))], now: wed, calendar: cal)
        check(w.done == [0] && w.next == 1, "session 1 stamped (twice counts once): session 2 is next")
        w = ExercisePlans.week(of: first, marks: [mark(1, day(2026, 11, 23))], now: wed, calendar: cal)
        check(w.done == [1] && w.next == 0, "the order is offered, not locked: session 2 done first, session 1 is still next")
        w = ExercisePlans.week(of: first, marks: [mark(0, day(2026, 11, 23)), mark(1, day(2026, 11, 24)), mark(2, wed)], now: wed, calendar: cal)
        check(w.complete && w.next == nil && w.done.count == 3, "all three stamped: the week is complete")
        w = ExercisePlans.week(of: first, marks: [mark(0, day(2026, 11, 22)), mark(1, day(2026, 11, 16)), mark(2, day(2026, 11, 15)), mark(0, day(2026, 11, 30))],
                               now: wed, calendar: cal)
        check(w.done.isEmpty && w.next == 0 && w.lastWeek == 2, "last week's stamps do not count for this week (Sunday the 22nd was last week); it is shown as it was")
        w = ExercisePlans.week(of: first, marks: [mark(0, wed, "another-plan"), mark(7, wed)], now: wed, calendar: cal)
        check(w.done.isEmpty, "another plan's stamps, and a session the plan does not have, count for nothing")
        cal.firstWeekday = 1                                        // a region whose week starts on Sunday
        w = ExercisePlans.week(of: first, marks: [mark(0, day(2026, 11, 22))], now: wed, calendar: cal)
        check(w.done == [0], "the week is the region's own (Sunday first: the 22nd is this week)")

        // On the device.
        let suite = "movewell.check.plans"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        let store = ExercisePlans(defaults: d)
        check(store.own.isEmpty && store.active == nil && store.all.count == 4, "at first: the samples, none in use")
        store.use("no-such-plan")
        check(store.activeID == nil, "a plan that does not exist cannot be put in use")
        store.use(first.id)
        check(store.active?.id == first.id, "a sample plan in use")
        store.markDone(PlanSessionRef(planID: first.id, session: 0))
        store.markDone(PlanSessionRef(planID: first.id, session: 0))
        store.markDone(PlanSessionRef(planID: first.id, session: 9))
        check(store.marks.count == 1 && store.week(of: first).done == [0] && store.week(of: first).next == 1,
              "the person's stamp: once per session and day, and only on a session the plan has")
        store.unmark(PlanSessionRef(planID: first.id, session: 0))
        check(store.week(of: first).done.isEmpty, "a stamp taken back")
        store.markDone(PlanSessionRef(planID: first.id, session: 1))
        // The person's own copy, changed.
        let copy = store.copy(first.id)!
        check(!copy.sample && copy.id != first.id && copy.name == tr("%@ (copy)", first.name) && copy.sessions.map { $0.steps.map(\.exerciseID) } == first.sessions.map { $0.steps.map(\.exerciseID) }
              && copy.sessions[0].id != first.sessions[0].id, "a copy of a sample is the person's own, with new IDs")
        var edited = copy
        edited.sessions[0].steps.removeLast()
        edited.sessions[0].name = "  Morning  "
        edited.restSeconds = 45
        store.update(edited)
        store.use(copy.id)
        store.markDone(PlanSessionRef(planID: copy.id, session: 0))
        check(store.plan(copy.id)?.restSeconds == 45 && ExercisePlans.sessionTitle(store.plan(copy.id)!, 0) == "Morning"
              && ExercisePlans.sessionTitle(store.plan(copy.id)!, 1) == tr("Session %lld", 2), "the copy is changed; a session's own name, or its number")
        var changed = store.plan(copy.id)!
        changed.sessions[1].steps.removeLast()
        store.update(changed)
        check(store.week(of: store.plan(copy.id)!).done == [0], "changing a session's exercises keeps the week's stamps")
        changed = store.plan(copy.id)!
        changed.sessions.swapAt(0, 1)
        store.update(changed)
        check(store.week(of: store.plan(copy.id)!).done.isEmpty && store.week(of: first).done == [1],
              "moving sessions drops that plan's stamps (they would name another session); other plans keep theirs")
        var sample = first
        sample.name = "Changed"
        store.update(sample)
        check(store.plan(first.id)?.name == first.name, "a sample plan is never changed")
        let own = store.create(name: " ", sessions: [PlanSession(steps: [RoutineStep(exerciseID: "deskbreak_chair_neck_turn")])])
        check(own.name == tr("My plan") && store.suggestedName() == tr("My plan %lld", 2) && store.own.first?.id == own.id, "a plan of one's own: a name is given, newest first")
        var many = own
        many.sessions = (0..<12).map { _ in PlanSession(steps: [RoutineStep(exerciseID: "deskbreak_chair_neck_turn")]) }
        store.update(many)
        check(store.plan(own.id)?.sessions.count == ExercisePlan.maxSessions, "seven sessions a week at most")
        // Saved and read again; deleting.
        let again = ExercisePlans(defaults: d)
        check(again.own == store.own && again.activeID == copy.id && again.marks == store.marks, "plans, the one in use and the stamps are read again as saved")
        store.delete(copy.id)
        check(store.plan(copy.id) == nil && store.activeID == nil && !store.marks.contains { $0.planID == copy.id }, "deleting a plan: its stamps go, and it is no longer in use")
        store.delete(first.id)
        check(store.plan(first.id) != nil, "a sample plan cannot be deleted")
        // Marks older than the kept days are dropped at the next stamp; a document that cannot be read is kept aside.
        let old = ExerciseNotes.dayKey(Calendar.current.date(byAdding: .day, value: -90, to: Date())!)
        d.set(try JSONEncoder().encode(["version": AnyCodable(1), "marks": AnyCodable([["plan": first.id, "session": 0, "day": old]])]), forKey: ExercisePlans.key)
        let aged = ExercisePlans(defaults: d)
        check(aged.marks.count == 1 && aged.own.isEmpty, "a document without plans is read with defaults")
        aged.markDone(PlanSessionRef(planID: first.id, session: 2))
        check(aged.marks.map(\.session) == [2], "stamps older than the kept days are dropped")
        d.set(Data("not json".utf8), forKey: ExercisePlans.key)
        let broken = ExercisePlans(defaults: d)
        check(broken.own.isEmpty && d.data(forKey: ExercisePlans.unreadableKey) == Data("not json".utf8), "an unreadable document is kept aside, never lost")
        d.removePersistentDomain(forName: suite)
    }

    @MainActor static func landing() {
        let a = ExerciseLandingRoutine(id: UUID(), name: "Morning", playable: 3)
        let b = ExerciseLandingRoutine(id: UUID(), name: "Evening", playable: 2)
        let empty = ExerciseLandingRoutine(id: UUID(), name: "Empty", playable: 0)
        let all = [a, b, empty]
        func pick(_ pinned: UUID?, _ last: UUID?, _ rs: [ExerciseLandingRoutine] = all, _ lib: ExerciseLandingLibrary = .ready) -> ExerciseLandingAction {
            ExerciseLandingAction.choose(pinned: pinned, lastUsed: last, routines: rs, library: lib)
        }
        check(pick(nil, nil, []) == .explore(note: nil), "first use (no profile, no routine): Explore exercises, nothing made up")
        check(pick(nil, nil) == .explore(note: nil), "routines but none pinned or followed: Explore, no routine claimed as the person's plan")
        check(pick(a.id, nil) == .startPinned(a) && pick(a.id, b.id) == .startPinned(a), "a pinned routine that plays comes first")
        check(pick(nil, b.id) == .openLast(b), "else the routine last followed, named")
        check(pick(UUID(), b.id) == .openLast(b) && pick(UUID(), nil) == .explore(note: .pinnedGone),
              "a deleted pinned routine: the last one, or Explore with a line saying so — no dead button")
        check(pick(empty.id, nil) == .explore(note: .pinnedEmpty(name: "Empty")) && pick(empty.id, b.id) == .openLast(b),
              "a pinned routine with nothing that plays is not offered")
        check(pick(nil, empty.id) == .explore(note: nil) && pick(nil, UUID()) == .explore(note: nil), "a last routine that is empty or gone falls through quietly")
        check(pick(a.id, b.id, all, .loading) == .none && pick(a.id, b.id, all, .failed) == .none, "nothing promoted while the library opens or if it failed")
        check(pick(a.id, nil).routineID == a.id && pick(nil, nil).routineID == nil, "the action names the routine it opens")

        let suite = "movewell.check.landing"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        check(ExerciseLandingMarks.pinned(d) == nil && ExerciseLandingMarks.lastUsed(d) == nil, "no marks at first")
        let store = ExerciseRoutines(defaults: d)
        let r = store.create(name: "Kept")
        let other = store.create(name: "Other")
        ExerciseLandingMarks.pin(r.id, d)
        ExerciseLandingMarks.recordUsed(r.id, d)
        check(ExerciseLandingMarks.pinned(d) == r.id && ExerciseLandingMarks.lastUsed(d) == r.id, "pinned and last kept in their own keys")
        ExerciseLandingMarks.pin(other.id, d)
        check(ExerciseLandingMarks.pinned(d) == other.id, "one pinned routine at most")
        store.delete(other.id)
        check(ExerciseLandingMarks.pinned(d) == nil && ExerciseLandingMarks.lastUsed(d) == r.id, "deleting a routine forgets it as pinned, keeps the other mark")
        store.delete(r.id)
        check(ExerciseLandingMarks.lastUsed(d) == nil, "…and as last followed")
        d.set("not-a-uuid", forKey: ExerciseLandingMarks.pinnedKey)
        check(ExerciseLandingMarks.pinned(d) == nil, "an unreadable mark reads as none")
        check(d.data(forKey: ExerciseRoutines.key) != nil, "the routines' own storage is unchanged in format (still its document)")
        d.removePersistentDomain(forName: suite)
    }

    /// Today's one thing to start (ExerciseToday.swift, 2026-11-28): the pinned routine, the plan in use, the last
    /// routine, or the way to a plan — one, never two.
    @MainActor static func today() {
        let pinned = ExerciseLandingRoutine(id: UUID(), name: "Morning", playable: 3)
        let last = ExerciseLandingRoutine(id: UUID(), name: "Evening", playable: 2)
        let due = ExerciseTodayPlan(next: 1, playable: 6)
        let stamped = ExerciseTodayPlan(next: nil, playable: 0)
        let unplayable = ExerciseTodayPlan(next: 0, playable: 0)
        func pick(_ plan: ExerciseTodayPlan?, _ landing: ExerciseLandingAction) -> ExerciseTodayAction {
            ExerciseTodayAction.choose(plan: plan, landing: landing)
        }
        check(pick(nil, .explore(note: nil)) == .choosePlan(note: nil), "first use: the way to choose a plan, nothing made up")
        check(pick(due, .explore(note: nil)) == .planSession(1), "a plan in use: its next session of this week is the one thing to start")
        check(pick(due, .startPinned(pinned)) == .routine(pinned, pinned: true) && pick(nil, .startPinned(pinned)) == .routine(pinned, pinned: true),
              "a pinned routine keeps the top, with or without a plan (\"Show first on the Exercise screen\")")
        check(pick(due, .openLast(last)) == .planSession(1) && pick(stamped, .openLast(last)) == .plan,
              "the plan in use comes before the routine merely followed last — also when its week is stamped")
        check(pick(nil, .openLast(last)) == .routine(last, pinned: false), "no plan, nothing pinned: the routine last followed, named")
        check(pick(stamped, .explore(note: nil)) == .plan && pick(unplayable, .explore(note: nil)) == .plan,
              "a stamped week, or a session with nothing that plays: the plan as it stands, no session offered")
        check(pick(nil, .explore(note: .pinnedGone)) == .choosePlan(note: .pinnedGone)
              && pick(nil, .explore(note: .pinnedEmpty(name: "Empty"))) == .choosePlan(note: .pinnedEmpty(name: "Empty")),
              "a pinned routine that is gone or empty is said so beside the way to a plan — no dead button")
        check(pick(due, .none) == .none && pick(nil, .none) == .none, "nothing offered while the library opens or if it failed")
        let every: [ExerciseTodayAction] = [pick(nil, .explore(note: nil)), pick(due, .explore(note: nil)), pick(due, .startPinned(pinned)),
                                            pick(stamped, .openLast(last)), pick(nil, .openLast(last)), pick(due, .none)]
        check(every.map(\.starts) == [false, true, true, false, true, false], "the card starts something only for a session or a routine")
        check(ExercisePage.allCases == [.today, .library, .mine], "three pages: today, and two one level down")

        let suite = "movewell.check.today"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        let id = UUID()
        ExerciseLandingMarks.pin(id, d)
        check(ExerciseLandingMarks.pinned(d) == id, "a routine is pinned…")
        ExerciseLandingMarks.pin(nil, d)
        check(ExerciseLandingMarks.pinned(d) == nil, "…and choosing a plan can give the top back (the pin is cleared, nothing else)")
        d.removePersistentDomain(forName: suite)
    }
}
