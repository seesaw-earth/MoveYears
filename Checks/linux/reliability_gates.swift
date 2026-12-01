// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Gate A's safety and formal-result checks (plan R-03, R-04, R-05), Foundation only:
//   - the unattended tier from conditions met / not met / not known (T05);
//   - the formal result gate: interrupted trials, and trials stopped without a tester's judgement, are neither a value
//     nor "not able"; the better walk and an SPPB from one session's trials (T04); the dual-task prerequisite;
//   - one hand's tapping attempt: stale and repeated callbacks, the window locked at Go, touches held at Stop (T06,
//     T07, T09); saving the touches and the result together (T08).
import Foundation

extension ReliabilityHarness {
    static func gates() throws {
        try unattendedTier()
        try formalResults()
        try tappingAttempts()
    }

    // MARK: R-03

    static func unattendedTier() throws {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let recentLow = (points: 1, date: now.addingTimeInterval(-10 * 86_400))
        func tier(fell: Bool? = false, unsteady: Bool? = false, worried: Bool? = false, aid: Bool? = false,
                  frail: (points: Int, date: Date)?) -> UnattendedEligibility {
            UnattendedEligibility.evaluate(fell: fell, unsteady: unsteady, worried: worried, walkingAid: aid, frail: frail, now: now)
        }
        check(tier(frail: recentLow).tier == .green, "green: every condition known and met (FRAIL 1, 10 days ago)")
        let noFrail = tier(frail: nil)
        check(noFrail.tier == .yellow && noFrail.unknown == [.frailBelowThree], "T05: FRAIL absent is not 0 points: yellow, and said to be missing")
        check(tier(frail: (1, now.addingTimeInterval(-200 * 86_400))).tier == .yellow, "a FRAIL result older than 90 days is not known for today")
        check(tier(frail: (1, now.addingTimeInterval(86_400))).unknown == [.frailBelowThree], "a FRAIL result dated in the future is not used")
        let frail3 = tier(frail: (3, now))
        check(frail3.tier == .yellow && frail3.states[.frailBelowThree] == .notSatisfied && frail3.unknown.isEmpty, "FRAIL 3: not met")
        check(tier(aid: nil, frail: recentLow).unknown == [.noWalkingAid], "an unanswered question keeps it yellow")
        check([tier(fell: true, frail: recentLow), tier(unsteady: true, frail: recentLow), tier(worried: true, frail: recentLow),
               tier(aid: true, frail: recentLow)].allSatisfy { $0.tier == .yellow }, "any yes: yellow")
    }

    // MARK: R-04

    static func formalResults() throws {
        let root = ProcessInfo.processInfo.environment["MOVEWELL_ROOT"]!
        let std = try AssessmentStandards(data: Data(contentsOf: URL(fileURLWithPath: root + "/MoveWell/Assessment/Resources/standards.json")))
        let day = Date(timeIntervalSince1970: 1_790_000_000)
        func at(_ minutes: Double) -> Date { day.addingTimeInterval(minutes * 60) }
        func walk(_ seconds: Double, _ when: Double, session: UUID?, interrupted: Bool = false) -> CheckRecord {
            var c = TestConditions(); c.tester = .family; c.sessionID = session
            var r = CheckRecord(date: at(when), kind: .walk4m, conditions: c, timed: TimedResult(seconds: seconds))
            if interrupted { r.stopped = true; r.interrupted = true }
            return r
        }
        var stoppedAlone = CheckRecord(date: at(0), kind: .chair30, timed: TimedResult(count: 7))
        stoppedAlone.stopped = true                                    // an unattended session stopped while it ran
        var unableChair = CheckRecord(date: at(1), kind: .chair5, timed: TimedResult(unable: true))
        unableChair.stopped = true                                     // the helper's "Stop the test (not finished)"
        let interruptedWalk = walk(3.0, 2, session: nil, interrupted: true)
        let gate = CheckSummary(std: std, person: nil, records: [stoppedAlone, unableChair, interruptedWalk])
        check(!gate.eligible(stoppedAlone) && gate.scored(stoppedAlone) == nil && gate.latest(.chair30) == nil,
              "a trial stopped without a tester's judgement: its partial count is not a result")
        check(!gate.eligible(interruptedWalk) && gate.scored(interruptedWalk) == nil && gate.latest(.walk4m) == nil,
              "an interrupted walk: no value, and not \"not able\"")
        check(gate.eligible(unableChair) && gate.scored(unableChair) == nil && gate.latest(.chair5) == unableChair,
              "the tester's \"not finished\": an inability, which the SPPB scores as 0")
        check(gate.stsPower(stoppedAlone) == nil, "no sit-to-stand power from a stopped trial")

        // T04: two walking sessions on one day; the formal choice stays inside a session.
        let a = UUID(), b = UUID()
        let walks = [walk(4.0, 10, session: a), walk(3.6, 12, session: a), walk(5.0, 300, session: b), walk(4.8, 302, session: b),
                     walk(3.0, 303, session: b, interrupted: true)]
        let s = CheckSummary(std: std, person: nil, records: walks)
        check(s.bestWalk()?.timed?.seconds == 4.8, "T04: the better walk of the latest session (4.8 s), not of the day (3.6 s), never an interrupted one")
        check(s.bestWalk(session: a)?.timed?.seconds == 3.6, "T04: a named session: its own better walk")
        let legacy = [walk(4.2, 20, session: nil), walk(3.9, 22, session: nil)]
        check(CheckSummary(std: std, person: nil, records: legacy).bestWalk()?.timed?.seconds == 3.9,
              "older records without sessions: grouped by day, as before")
        check(CheckSummary(std: std, person: nil, records: legacy + [walk(4.4, 40, session: b)]).bestWalk()?.timed?.seconds == 4.4,
              "a session's walk is not compared with older same-day walks")
        // SPPB: one battery's trials only; otherwise a retrospective summary that says so.
        func balance(_ when: Double, session: UUID?) -> CheckRecord {
            var c = TestConditions(); c.sessionID = session
            return CheckRecord(date: at(when), kind: .balance, conditions: c, timed: TimedResult(stances: [
                StanceHold(stance: "side_by_side", seconds: 10, completed: true), StanceHold(stance: "semi_tandem", seconds: 10, completed: true),
                StanceHold(stance: "tandem", seconds: 10, completed: true)]))
        }
        func chair(_ secs: Double, _ when: Double, session: UUID?) -> CheckRecord {
            var c = TestConditions(); c.sessionID = session
            return CheckRecord(date: at(when), kind: .chair5, conditions: c, timed: TimedResult(seconds: secs))
        }
        let battery = UUID()
        let mixed = CheckSummary(std: std, person: nil, records: [balance(0, session: battery), walk(4.0, 2, session: battery),
                                                                  chair(11, 2000, session: nil)])
        check(mixed.sppb().result != nil && !mixed.sppb().oneSession, "an SPPB put together from separate sittings is marked as such")
        check(mixed.sppb(session: battery).result == nil && mixed.sppb(session: battery).missing == [.chair5],
              "the guided check's own SPPB: its missing chair stands are missing, not taken from another day")
        let whole = CheckSummary(std: std, person: nil, records: [balance(0, session: battery), walk(4.0, 2, session: battery),
                                                                  chair(11, 4, session: battery)])
        check(whole.sppb(session: battery).result != nil && whole.sppb(session: battery).oneSession, "one battery: complete, from one session")
        // Sessions as the test page lists them, in two time zones.
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        var far = Calendar(identifier: .gregorian); far.timeZone = TimeZone(identifier: "Pacific/Kiritimati")!
        let listed = TestSessions.of(.walk4m, records: walks, summary: s, calendar: utc)
        let listedFar = TestSessions.of(.walk4m, records: walks, summary: s, calendar: far)
        check(listed.count == 2 && listed.map(\.sessionID) == listedFar.map(\.sessionID) && listed.map(\.counted.id) == listedFar.map(\.counted.id),
              "T04: sittings are the same sessions in any time zone")
        check(listed.first?.counted.timed?.seconds == 4.8, "the session counts its better eligible walk")
        let tail = [chair(12, 0, session: a), { var r = chair(9, 5, session: a); r.interrupted = true; r.stopped = true; return r }()]
        check(TestSessions.counted(tail, CheckSummary(std: std, person: nil, records: tail)).timed?.seconds == 12,
              "an interrupted last trial is not the one that counts")
        // The dual-task TUG's prerequisite.
        func tug(_ secs: Double, tester: Tester = .family, interrupted: Bool = false) -> CheckRecord {
            var c = TestConditions(); c.tester = tester; c.walkingAid = .none
            var r = CheckRecord(date: Date(), kind: .tug, conditions: c, timed: TimedResult(seconds: secs))
            if interrupted { r.interrupted = true; r.stopped = true }
            return r
        }
        check(CheckSummary(std: std, person: nil, records: [tug(9, interrupted: true)]).singleTaskTUG() == nil,
              "an interrupted TUG is no prerequisite for the dual task")
        let prior = tug(10)
        check(CheckSummary(std: std, person: nil, records: [prior, tug(9, tester: .selfAlone)]).singleTaskTUG()?.id == prior.id,
              "the prerequisite is an identified, helper-timed TUG")

        // The result page's status beside the number (UX roadmap 1.1) says what the gate decides, never more or less.
        var pending = CheckRecord(date: at(3), kind: .chair5, conditions: TestConditions(), timed: TimedResult(seconds: 11))
        pending.conditions?.proposed = VideoTimingProposal(start: 1, startSource: "heard", end: 12)
        var reviewed = pending
        reviewed.timed?.review = VideoTimingReview(start: 1.1, end: 12.0, reviewer: .family, date: day)
        var arms = chair(10, 6, session: nil)
        arms.conditions?.usedArms = true
        let shown = [stoppedAlone, unableChair, interruptedWalk, pending, reviewed, arms, prior] + walks
        let everything = CheckSummary(std: std, person: nil, records: shown)
        check(shown.allSatisfy { CheckResultStatus.of($0, showsVideoEstimate: false).contains(where: \.notCounted) == !everything.eligible($0) },
              "a result is marked as not counted exactly when the gate leaves it out")
        check(CheckResultStatus.of(stoppedAlone, showsVideoEstimate: false) == [.stopped]
              && CheckResultStatus.of(interruptedWalk, showsVideoEstimate: false) == [.interrupted]
              && CheckResultStatus.of(unableChair, showsVideoEstimate: false).isEmpty,
              "stopped and interrupted are told apart; the tester's \"not able\" is a result, with no warning")
        check(CheckResultStatus.of(pending, showsVideoEstimate: false) == [.timingNeedsReview]
              && CheckResultStatus.of(reviewed, showsVideoEstimate: false).isEmpty,
              "a time from the video says it needs review until a person checks it")
        check(CheckResultStatus.of(arms, showsVideoEstimate: true) == [.videoEstimate, .armsUsed] && everything.scored(arms) == nil,
              "a video estimate and a chair test with the arms are named beside the value (the arms one is compared with nothing)")
    }

    // MARK: R-05

    static func tappingAttempts() throws {
        let targets = [TouchTarget(x: 100, y: 100, r: 40), TouchTarget(x: 100, y: 500, r: 40)]
        func attempt() -> TapAttempt { TapAttempt(hand: "right", targets: targets, width: 200, height: 600, duration: 30) }

        // T06: cancelled during Ready, then stale callbacks.
        var first = attempt()
        let firstID = first.id
        first.cancel()
        check(!first.go(attempt: firstID, at: 10) && first.status == .cancelled, "T06: Go after cancelling does not start the attempt")
        var second = attempt()
        check(!second.go(attempt: firstID, at: 11) && second.status == .waitingForGo, "T06: the old attempt's Go does not start the new one")
        check(second.go(attempt: second.id, at: 100), "the new attempt's own Go starts it")
        check(!second.deadlineReached(attempt: firstID) && second.status == .acquiring, "T06: the old attempt's timer does not end the new one")
        // T09: repeated callbacks are one transition.
        check(!second.go(attempt: second.id, at: 101) && second.goTime == 100, "T09: a second Go changes nothing")

        // T07: the window is locked at Go, by timestamps.
        second.touchDown(x: 100, y: 99, at: 99.5); second.touchUp(at: 99.6)        // before Go
        second.touchDown(x: 100, y: 100, at: 100.0); second.touchUp(at: 100.1)    // at Go
        second.touchDown(x: 100, y: 500, at: 129.9); second.touchUp(at: 130.2)    // lifts after the end: counted
        second.touchDown(x: 100, y: 100, at: 130.0); second.touchUp(at: 130.1)    // exactly at the end: counted (≤ 30 s)
        second.touchDown(x: 100, y: 500, at: 130.01); second.touchUp(at: 130.1)   // after the end, before the timer: not counted
        check(zip(second.taps.map(\.down), [0, 29.9, 30]).allSatisfy { abs($0 - $1) < 1e-9 } && second.taps.count == 3 && second.lateTouches == 1,
              "T07: touches count by their own time: [Go, Go + 30 s]; one after it, though before the timer, does not")
        check(second.taps[1].up > 30, "a touch down inside the window keeps its real lift time")
        check(second.deadlineReached(attempt: second.id) && !second.deadlineReached(attempt: second.id), "T09: the timer ends it once")
        second.touchDown(x: 100, y: 100, at: 135); second.touchUp(at: 135.1)      // the timer was late: still not counted
        check(second.taps.count == 3 && second.lateTouches == 1 && second.deadline == 130, "T07: a late timer does not lengthen the window")
        // A finger down at Stop.
        var held = attempt()
        held.go(attempt: held.id, at: 0)
        held.touchDown(x: 100, y: 100, at: 29.5)
        held.deadlineReached(attempt: held.id)
        check(held.trial?.events.isEmpty == true && held.trial?.heldAtEnd == 1, "a touch still down when saved does not count (heldAtEnd)")
        held.touchUp(at: 30.4)
        check(held.trial?.events.count == 1 && held.trial?.heldAtEnd == 0, "…its lift after Stop gives it its real time")
        check(attempt().trial == nil && { var c = attempt(); c.cancel(); return c.trial }() == nil, "only a complete attempt has a trial")
        if let t = second.trial {
            let result = TouchMeasures.taps(t.events, targets: t.targets, duration: t.duration)
            check(result.taps == 3 && t.attemptID == second.id && t.goSource == "speechStarted" && t.clock == "systemUptime",
                  "the trial names its attempt, Go's source and the clock; TouchMeasures counts its three taps")
        }

        // T08: the touches and the result are saved together.
        let record = CheckRecord(date: Date(), kind: .screenTap, touch: TouchResults(taps: [:]))
        var saved: [CheckRecord] = []
        struct WriteFailed: Error {}
        let failure = TouchEvidence.commit(record, trace: TouchTrace(), withoutTrace: false,
                                           saveTrace: { _, _ in throw WriteFailed() }, saveRecord: { saved.append($0) })
        check(failure != nil && saved.isEmpty, "T08: the touches cannot be saved: no result is saved as complete")
        _ = TouchEvidence.commit(record, trace: TouchTrace(), withoutTrace: true, saveTrace: { _, _ in throw WriteFailed() }, saveRecord: { saved.append($0) })
        check(saved.count == 1 && saved[0].touch?.traceMissing == true, "T08: kept by choice, it says its touches are missing")
        var traced: UUID?
        _ = TouchEvidence.commit(record, trace: TouchTrace(), withoutTrace: false, saveTrace: { _, id in traced = id }, saveRecord: { saved.append($0) })
        check(traced == record.id && saved.count == 2 && saved[1].touch?.traceMissing == nil, "saved together: touches under the record's ID")
    }
}
