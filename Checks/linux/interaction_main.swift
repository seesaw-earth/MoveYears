// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Choosing with the body (MoveWell/Interaction/PoseInteraction.swift), checked on synthetic people without iOS
// (Checks/linux/run.sh): the Pose Control plan's INT-02 … INT-09 at the level of the interaction and its gate, plus
// randomised runs with late, repeated and lost samples. Synthetic poses only: real people, cameras and TVs are a
// device test (VALIDATION.md).
import Foundation

private var passed = 0
private func check(_ ok: @autoclosure () -> Bool, _ what: String, line: UInt = #line) {
    guard ok() else { print("✗ \(what) (line \(line))"); exit(1) }
    passed += 1
    print("✓ \(what)")
}

/// A person facing the camera: their right shoulder on the picture's left. Torso 0.25 of the picture's height.
private struct Person {
    var cx = 0.5
    var shoulderY = 0.35
    var torso = 0.25
    var halfWidth = 0.09
    /// Each hand in body coordinates (across: towards its own side of a mirrored screen; down: from its shoulder), in
    /// torso lengths. Nil: not seen.
    var right: (across: Double, down: Double)? = (0.1, 1.0)
    var left: (across: Double, down: Double)? = (0.1, 1.0)
    var hips = true

    func body(mirrored: Bool = true) -> InteractionBody {
        let rs = InteractionPoint(x: cx - halfWidth, y: shoulderY), ls = InteractionPoint(x: cx + halfWidth, y: shoulderY)
        // A mirrored screen shows the person's right side on the screen's right: the picture's left.
        // A hand's own side of the screen is its shoulder's side of the picture, mirrored or not (a mirror flips both).
        func wrist(_ s: InteractionPoint, _ h: (across: Double, down: Double)?, ownSideInPicture: Double) -> InteractionPoint? {
            guard let h else { return nil }
            return InteractionPoint(x: s.x + ownSideInPicture * h.across * torso, y: s.y + h.down * torso)
        }
        return InteractionBody(leftShoulder: ls, rightShoulder: rs,
                               leftHip: hips ? InteractionPoint(x: ls.x - 0.01, y: shoulderY + torso) : nil,
                               rightHip: hips ? InteractionPoint(x: rs.x + 0.01, y: shoulderY + torso) : nil,
                               leftWrist: wrist(ls, left, ownSideInPicture: 1), rightWrist: wrist(rs, right, ownSideInPicture: -1))
    }
}

/// Positions of a raised right hand (mirrored screen): resting, on the screen's right, on the screen's left.
private let restUp = (across: 0.2, down: 0.15)
private let onRight = (across: 0.5, down: 0.15)
private let onLeft = (across: -0.1, down: 0.15)
private let down = (across: 0.1, down: 1.0)

private struct Runner {
    var i = PoseInteraction()
    var t = 0.0
    var generation: UInt64 = 1
    var commands: [InteractionCommand] = []
    let fps = 15.0

    /// Feed `seconds` of a still person at 15 frames a second.
    mutating func run(_ seconds: Double, _ p: Person, participant: InteractionParticipant = .locked, mirrored: Bool = true) {
        let n = Int((seconds * fps).rounded())
        for _ in 0..<n {
            t += 1 / fps
            if let c = i.update(InteractionSample(t: t, generation: generation, participant: participant, body: p.body(mirrored: mirrored))) {
                commands.append(c)
            }
        }
    }

    mutating func sample(_ p: Person, at time: Double, participant: InteractionParticipant = .locked, body: Bool = true) -> InteractionCommand? {
        let c = i.update(InteractionSample(t: time, generation: generation, participant: participant, body: body ? p.body() : nil))
        if let c { commands.append(c) }
        return c
    }
}

private func person(right: (across: Double, down: Double)?, left: (across: Double, down: Double)? = down) -> Person {
    var p = Person()
    p.right = right
    p.left = left
    return p
}

@main struct InteractionHarness {
    static func main() {
        geometry()
        basics()
        pageTransition()      // INT-02
        stale()               // INT-03
        lockedWindow()        // INT-04
        retainedArm()         // INT-05
        trackingLoss()        // INT-06
        bystander()           // INT-07
        seatedLeftHand()      // INT-08
        stillness()
        upperBodyRelease()
        randomised()
        print("interaction: \(passed) checks passed")
    }

    fileprivate static func open(_ r: inout Runner, _ targets: [InteractionZone: String] = [.left: "rest", .right: "next"], revision: UInt64 = 1) {
        r.i.setWindow(open: true)
        r.i.present(targets, revision: revision)
    }

    static func geometry() {
        let p = person(right: onRight)
        let hands = InteractionGeometry.hands(p.body(), mirrored: true)
        let right = hands.first { $0.hand == .right }
        check(right.map { abs($0.across - 0.5) < 1e-9 && abs($0.down - 0.15) < 1e-9 && $0.side == 1 } ?? false,
              "the right hand in torso lengths, on the screen's right in a mirror")
        let flipped = InteractionGeometry.hands(p.body(), mirrored: false).first { $0.hand == .right }
        check(flipped.map { $0.side == -1 } ?? false, "without a mirror the person's right hand is on the screen's left")
        var edgeOn = Person()
        edgeOn.halfWidth = 0.02
        check(InteractionGeometry.hands(edgeOn.body(), mirrored: true).isEmpty, "a body seen edge-on carries no choice")
        var noHips = person(right: onRight)
        noHips.hips = false
        let h = InteractionGeometry.hands(noHips.body(), mirrored: true).first { $0.hand == .right }
        check(h != nil, "without hips the shoulder width sets the scale")
    }

    static func basics() {
        var r = Runner()
        open(&r)
        r.run(0.6, person(right: down))
        check(r.i.phase == .idle, "window open, hands down: idle")
        r.run(0.2, person(right: restUp))
        check(r.i.phase == .engaging, "a raised hand engages after a moment")
        r.run(0.5, person(right: restUp))
        check(r.i.phase == .engaged && r.commands.isEmpty, "the raised hand at rest chooses nothing")
        r.run(0.6, person(right: onRight))
        check(r.i.phase == .hovering(.right) && r.i.progress > 0.3 && r.i.progress < 0.7 && r.commands.isEmpty, "on the right: the dwell fills")
        r.run(0.7, person(right: onRight))
        check(r.commands.count == 1 && r.commands[0].target == "next" && r.commands[0].zone == .right && r.commands[0].revision == 1,
              "after the dwell, one command for the choice on the right")
        check(r.i.phase == .waitRelease, "then the hand must come down")
        r.run(3, person(right: onRight))
        check(r.commands.count == 1, "holding on: no second command")
        r.run(0.5, person(right: down))
        r.run(0.7, person(right: restUp))
        r.run(1.3, person(right: onLeft))
        check(r.commands.count == 2 && r.commands[1].target == "rest" && r.commands[1].epoch == r.commands[0].epoch + 1,
              "lowered, raised again: the choice on the left, with the next epoch")
        // An empty zone: nothing to choose there.
        var e = Runner()
        open(&e, [.right: "next"])
        e.run(0.6, person(right: down))
        e.run(0.6, person(right: restUp))
        e.run(3, person(right: onLeft))
        check(e.commands.isEmpty && e.i.phase == .engaged, "no choice on the left: holding there does nothing")
        // A gate accepts it once, for its screen and epoch.
        var gate = InteractionGate()
        gate.present(allowed: ["rest", "next"], revision: 1, epoch: r.commands[0].epoch, open: true)
        check(gate.accept(r.commands[0]) == nil, "the gate accepts the command for its screen")
        check(gate.accept(r.commands[0]) == .duplicate, "and not the same one twice")
    }

    /// INT-02: a target held across a page transition gives at most one command; the hand must come down.
    static func pageTransition() {
        var r = Runner()
        open(&r)
        r.run(0.6, person(right: down))
        r.run(0.6, person(right: restUp))
        r.run(1.4, person(right: onRight))
        check(r.commands.count == 1, "INT-02: the first screen's command")
        r.i.present([.left: "repeat", .right: "continue"], revision: 2)
        r.run(5, person(right: onRight))
        check(r.commands.count == 1, "INT-02: the next screen, same hand still on the right: nothing")
        // A screen change in the middle of a hold also starts afresh.
        var m = Runner()
        open(&m)
        m.run(0.6, person(right: down))
        m.run(0.6, person(right: restUp))
        m.run(0.8, person(right: onRight))
        m.i.present([.left: "a", .right: "b"], revision: 2)
        m.run(2, person(right: onRight))
        check(m.commands.isEmpty, "INT-02: a hold under way when the screen changed counts for neither screen")
        m.run(0.5, person(right: down))
        m.run(0.6, person(right: restUp))
        m.run(1.4, person(right: onRight))
        check(m.commands.count == 1 && m.commands[0].target == "b" && m.commands[0].revision == 2, "INT-02: then a fresh choice on the new screen")
    }

    /// INT-03: late frames, repeated frames, a new camera generation, commands of an earlier screen.
    static func stale() {
        var r = Runner()
        open(&r)
        r.run(0.6, person(right: down))
        r.run(0.6, person(right: restUp))
        let p = person(right: onRight)
        // Repeated and out-of-order frames add nothing: 1.4 s of timestamps, each sent three times, one late.
        var t = r.t
        for _ in 0..<10 {
            t += 1 / 15
            _ = r.sample(p, at: t)
            _ = r.sample(p, at: t)
            _ = r.sample(p, at: t - 0.5)
        }
        check(r.commands.isEmpty && r.i.progress < 0.6, "INT-03: repeated and late frames do not fill the dwell faster")
        r.t = t
        r.run(0.7, p)
        check(r.commands.count == 1, "INT-03: the dwell completes on fresh frames only")
        // A new camera generation in the middle of a hold.
        var g = Runner()
        open(&g)
        g.run(0.6, person(right: down))
        g.run(0.6, person(right: restUp))
        g.run(1.0, person(right: onRight))
        g.generation = 2
        g.run(2, person(right: onRight))
        check(g.commands.isEmpty, "INT-03: a new camera generation starts afresh (the hand must come down)")
        // The gate refuses a command of an earlier screen or window.
        var gate = InteractionGate()
        let old = InteractionCommand(target: "next", zone: .right, epoch: 3, revision: 1, t: 1)
        gate.present(allowed: ["next"], revision: 2, epoch: 3, open: true)
        check(gate.accept(old) == .staleRevision, "INT-03: a command from the screen before is refused")
        gate.present(allowed: ["next"], revision: 1, epoch: 4, open: true)
        check(gate.accept(old) == .staleEpoch, "INT-03: a command from before the window closed is refused")
        gate.present(allowed: ["rest"], revision: 1, epoch: 3, open: true)
        check(gate.accept(old) == .notAllowed, "INT-03: a choice the screen does not offer is refused")
        gate.close()
        check(gate.accept(old) == .closed, "INT-03: nothing while the window is closed")
    }

    /// INT-04: arm raises during an exercise (window closed) never navigate.
    static func lockedWindow() {
        var r = Runner()
        open(&r)
        r.run(0.6, person(right: down))
        r.i.setWindow(open: false)
        // A shoulder exercise: arms up, out to both sides, held — for a minute.
        for k in 0..<20 {
            r.run(1.5, person(right: k % 2 == 0 ? onRight : (across: 0.9, down: -0.8), left: k % 2 == 0 ? onLeft : (across: 0.9, down: -0.8)))
        }
        check(r.commands.isEmpty && r.i.phase == .disarmed, "INT-04: a minute of arm raises with the window closed: no command")
    }

    /// INT-05: the window reopens while the arm is still up (from Ready, or from the exercise): lower it first.
    static func retainedArm() {
        var r = Runner()
        open(&r)
        r.run(0.6, person(right: down))
        r.run(0.6, person(right: restUp))
        r.run(1.4, person(right: onRight))
        check(r.commands.count == 1, "INT-05: Ready chosen")
        r.i.setWindow(open: false)
        r.run(10, person(right: onRight))
        r.i.setWindow(open: true)
        r.i.present([.left: "rest", .right: "next"], revision: 2)
        r.run(5, person(right: onRight))
        check(r.commands.count == 1 && r.i.phase == .waitRelease, "INT-05: the arm kept up through the exercise chooses nothing after it")
        r.run(0.2, person(right: down))
        r.run(0.6, person(right: restUp))
        r.run(1.4, person(right: onRight))
        check(r.commands.count == 1, "INT-05: lowered for less than the release time: still nothing")
        r.run(0.5, person(right: down))
        r.run(0.6, person(right: restUp))
        r.run(1.4, person(right: onRight))
        check(r.commands.count == 2, "INT-05: lowered long enough, then a deliberate choice")
    }

    /// INT-06: tracking lost during a hold, and a stalled camera.
    static func trackingLoss() {
        var r = Runner()
        open(&r)
        r.run(0.6, person(right: down))
        r.run(0.6, person(right: restUp))
        r.run(1.0, person(right: onRight))
        _ = r.sample(person(right: onRight), at: r.t + 1 / 15, body: false)
        r.t += 1 / 15
        r.run(0.6, person(right: onRight))
        check(r.commands.isEmpty, "INT-06: one frame without the person clears the dwell")
        // The camera stalls for 2 s in the middle of a hold: the gap counts for nothing.
        var s = Runner()
        open(&s)
        s.run(0.6, person(right: down))
        s.run(0.6, person(right: restUp))
        s.run(0.8, person(right: onRight))
        s.t += 2
        s.run(0.5, person(right: onRight))
        check(s.commands.isEmpty && s.i.progress < 0.5, "INT-06: a stalled camera adds nothing to the dwell")
        s.run(0.8, person(right: onRight))
        check(s.commands.count == 1, "INT-06: the dwell fills again on fresh frames")
        // The hand out of view: not a choice, and not a release either.
        var o = Runner()
        open(&o)
        o.run(0.6, person(right: down))
        o.run(0.6, person(right: restUp))
        o.run(1.4, person(right: onRight))
        o.run(2, person(right: nil, left: nil))
        o.run(0.6, person(right: restUp))
        o.run(1.4, person(right: onRight))
        check(o.commands.count == 1, "INT-06: a hand out of view is not taken as lowered")
    }

    /// INT-07: someone else in view, or the person lost: control freezes and needs the same person again.
    static func bystander() {
        var r = Runner()
        open(&r)
        r.run(0.6, person(right: down))
        r.run(0.6, person(right: restUp))
        r.run(0.9, person(right: onRight))
        r.run(0.3, person(right: onRight), participant: .ambiguous)
        check(r.i.phase == .frozen && r.i.progress == 0, "INT-07: a second person in view: frozen, the dwell cleared")
        r.run(3, person(right: onRight), participant: .ambiguous)
        check(r.commands.isEmpty, "INT-07: no command while the person is not certain")
        r.run(2, person(right: onRight))
        check(r.commands.isEmpty && r.i.phase == .waitRelease, "INT-07: back to one person: the hand must come down first")
        r.run(0.5, person(right: down))
        r.run(0.6, person(right: restUp))
        r.run(1.4, person(right: onRight))
        check(r.commands.count == 1, "INT-07: then the person chooses again")
        var l = Runner()
        open(&l)
        l.run(0.6, person(right: down))
        l.run(0.6, person(right: restUp))
        l.run(1.0, person(right: onRight))
        l.run(1.0, person(right: onRight), participant: .lost)
        l.run(0.3, person(right: down))
        check(l.i.phase == .frozen, "INT-07: found again: not before the reacquiring time")
    }

    /// INT-08: seated, the left hand, a small reach, a longer dwell.
    static func seatedLeftHand() {
        var profile = InteractionProfile()
        profile.hand = .left
        profile.dwell = 2.0
        profile.raise = 0.45
        var r = Runner()
        r.i = PoseInteraction(profile: profile)
        open(&r)
        var seated = Person()
        seated.shoulderY = 0.5
        seated.torso = 0.2
        seated.right = down
        seated.left = down
        r.run(0.6, seated)
        // The right hand chooses nothing: the profile says left.
        seated.right = (0.5, 0.15)
        r.run(3, seated)
        check(r.commands.isEmpty, "INT-08: the hand not chosen in the profile does nothing")
        seated.right = down
        // The left hand only to the chest (0.4 below the shoulder), moved a little towards its own side.
        seated.left = (0.2, 0.4)
        r.run(0.6, seated)
        seated.left = (0.45, 0.4)
        r.run(1.5, seated)
        check(r.commands.isEmpty, "INT-08: a longer dwell in the profile: not yet")
        r.run(0.7, seated)
        // A mirrored screen shows the left hand on the screen's left: its own side is the left choice.
        check(r.commands.count == 1 && r.commands[0].zone == .left && r.commands[0].target == "rest",
              "INT-08: seated, left hand at chest height: the choice on the left")
    }

    // MARK: only the upper body in the picture: a lowered hand leaves it

    /// Seated at a table: after a choice the hands go down, out of the picture or under the table. With the whole body
    /// in view an unseen hand is never taken as lowered; with upper-body framing (`unseenLowered`) it is, after a
    /// moment, as long as the shoulders are still seen.
    static func upperBodyRelease() {
        // The whole body (the default): both hands out of sight never release.
        var whole = Runner()
        open(&whole)
        whole.run(3.0, person(right: nil, left: nil))
        check(whole.i.phase == .waitRelease && !whole.i.handsLowered, "whole-body framing: hands out of sight are not taken as lowered")
        whole.run(1.0, person(right: restUp, left: nil))
        check(whole.i.phase == .waitRelease, "…so a hand that then comes up chooses nothing yet")

        var profile = InteractionProfile()
        profile.unseenLowered = 0.5
        var r = Runner(i: PoseInteraction(profile: profile))
        open(&r)
        // A hand up from before, on a choice: nothing until it has come down.
        r.run(2.5, person(right: onRight, left: nil))
        check(r.commands.isEmpty && r.i.phase == .waitRelease, "upper body: a hand up when the screen appears still chooses nothing")
        // Both hands leave the picture: lowered after `unseenLowered` + `release`, not before.
        r.run(0.6, person(right: nil, left: nil))
        check(r.i.phase == .waitRelease && !r.i.handsLowered, "upper body: out of sight for 0.6 s is not yet lowered")
        r.run(0.5, person(right: nil, left: nil))
        check(r.i.handsLowered && r.i.phase == .idle, "upper body: out of sight for 1.1 s (0.5 s unseen + 0.4 s) counts as lowered")
        // The hand comes back up, moves to a choice, holds: one command.
        r.run(0.6, person(right: restUp, left: nil))
        r.run(1.5, person(right: onRight, left: nil))
        check(r.commands.map(\.target) == ["next"], "upper body: then the hand chooses, once")
        // After the command the same hand still up: no second command; out of sight again: released again.
        open(&r, [.left: "rest", .right: "again"], revision: 2)
        r.run(2.0, person(right: onRight, left: nil))
        check(r.commands.count == 1, "upper body: the hold that chose does not choose again on the next screen")
        r.run(1.2, person(right: nil, left: nil))
        r.run(0.6, person(right: restUp, left: nil))
        r.run(1.5, person(right: onRight, left: nil))
        check(r.commands.map(\.target) == ["next", "again"], "upper body: lowered out of sight, then the next choice")

        // The shoulders gone too (the person left, or turned away): nothing is taken as lowered.
        var gone = Runner(i: PoseInteraction(profile: profile))
        open(&gone)
        var noShoulders = person(right: nil, left: nil)
        noShoulders.halfWidth = 0            // the shoulders one behind the other: no frame
        gone.run(3.0, noShoulders)
        check(!gone.i.handsLowered && gone.i.phase == .waitRelease, "upper body: no shoulders seen, nothing taken as lowered")
        // A stalled camera: the time of a gap is not counted for an unseen hand either.
        var gap = Runner(i: PoseInteraction(profile: profile))
        open(&gap)
        _ = gap.sample(person(right: nil, left: nil), at: 1.0)
        _ = gap.sample(person(right: nil, left: nil), at: 1.05)
        _ = gap.sample(person(right: nil, left: nil), at: 5.0)       // 4 s without a frame
        check(!gap.i.handsLowered, "upper body: a gap in the frames does not count as time out of sight")
        gap.t = 5.0
        gap.run(1.1, person(right: nil, left: nil))
        check(gap.i.handsLowered, "…fresh frames do")
        // One hand chosen in Settings: only that hand matters.
        var one = profile
        one.hand = .right
        var single = Runner(i: PoseInteraction(profile: one))
        open(&single)
        single.run(1.2, person(right: nil, left: onLeft))
        check(single.i.handsLowered, "upper body, right hand chosen: the left hand up does not hold the release")
        // A hand seen low releases as before (0.4 s), without waiting for the other to be seen.
        var seen = Runner(i: PoseInteraction(profile: profile))
        open(&seen)
        seen.run(0.3, person(right: down, left: nil))
        check(!seen.i.handsLowered, "upper body: 0.3 s is too short for any release")
        seen.run(0.8, person(right: down, left: nil))
        check(seen.i.handsLowered, "upper body: one hand seen low and the other out of sight: lowered")
    }

    static func stillness() {
        var r = Runner()
        open(&r)
        r.run(0.6, person(right: down))
        r.run(0.6, person(right: restUp))
        // Waving inside the right zone, 15 times a second: too fast to count.
        for k in 0..<45 {
            r.run(1 / 15, person(right: (across: k % 2 == 0 ? 0.45 : 0.75, down: 0.15)))
        }
        check(r.commands.isEmpty, "a hand moving fast adds nothing to the dwell")
        // Jitter at the zone's edge: inside the hysteresis it stays on the choice.
        var j = Runner()
        open(&j)
        j.run(0.6, person(right: down))
        j.run(0.6, person(right: restUp))
        j.run(0.3, person(right: (across: 0.45, down: 0.15)))
        for k in 0..<18 {
            j.run(1 / 15, person(right: (across: k % 2 == 0 ? 0.40 : 0.36, down: 0.15)))
        }
        j.run(0.3, person(right: (across: 0.37, down: 0.15)))
        check(j.commands.count == 1, "small jitter at the zone's edge keeps the choice (hysteresis)")
    }

    /// Randomised runs: late, repeated and lost samples, bystanders, screens changing, the window opening and closing.
    /// Invariants: no command while the window is closed or the person uncertain; never two commands on one screen
    /// without the hand lowered in between; every command's hold took at least the dwell in fresh samples.
    static func randomised() {
        var rng = SplitMix(seed: 20261127)
        var total = 0
        for run in 0..<400 {
            var i = PoseInteraction()
            var t = 0.0
            var open = false
            var revision: UInt64 = 1
            var lowered = 0.0
            var loweredSinceCommand = true
            var participant = InteractionParticipant.locked
            var pos = down
            for _ in 0..<1500 {
                // Events a few times a minute; mostly regular frames, with repeats, late frames, gaps and misses.
                let r = rng.next() % 1000
                if r < 6 { open.toggle(); i.setWindow(open: open) }
                else if r < 12 { revision += 1; i.present([.left: "a", .right: "b"], revision: revision) }
                else if r < 16 { participant = [.locked, .locked, .ambiguous, .lost][Int(rng.next() % 4)] }
                else if r < 50 { pos = [down, down, restUp, onRight, onLeft, (across: 0.3, down: 0.6)][Int(rng.next() % 6)] }
                let dt = [1.0 / 15, 1.0 / 15, 1.0 / 15, 1.0 / 15, 1.0 / 15, 1.0 / 15, 1.0 / 15, 0.0, -0.1, 0.4][Int(rng.next() % 10)]
                let ts = t + dt
                let seen = rng.next() % 50 != 0
                if dt > 0 { t = ts }
                var p = person(right: pos)
                if !seen { p.right = nil }
                let before = i.phase
                let c = i.update(InteractionSample(t: ts, generation: 1, participant: participant, body: p.body()))
                if pos.down > 0.55, seen { lowered += max(0, dt) } else { lowered = 0 }
                if lowered >= 0.4 { loweredSinceCommand = true }
                if let c {
                    total += 1
                    guard open, participant == .locked else { check(false, "random run \(run): a command while closed or uncertain"); return }
                    guard loweredSinceCommand else { check(false, "random run \(run): two commands without the hand lowered between"); return }
                    guard c.t == ts, c.revision == revision else { check(false, "random run \(run): a command not for this sample's screen"); return }
                    guard case .hovering = before else { check(false, "random run \(run): a command without a hold under way"); return }
                    loweredSinceCommand = false
                }
            }
        }
        check(total > 50, "400 random runs of 100 s (600,000 samples, \(total) commands): none while closed or uncertain, none without a hold, never two without lowering the hand between")
    }
}

/// A small deterministic generator (the runs are the same every time).
private struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
