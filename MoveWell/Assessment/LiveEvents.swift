// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Live events for the unattended mode (one iPhone on a stand, a TV as the screen, nobody beside the person): what
// the phone has to notice while a test runs — the person in place and still, each full stand, when to say Stop, the
// end of a walk, a step out of a balance position, a knee reaching its target, a curl, and someone who may have
// fallen. These read the live 2D pose (YOLO26n, COCO-17, about 15 frames a second, the person picked out by the
// tracker) and only run the test and propose its start and end for a person to review frame by frame; the
// measurements still come from the recorded video (Measures.swift, NeuroMeasures.swift).
//
// Mirrors Research/elder-assessment/elder/live.py line by line; Tests/AssessmentKitTests checks the two agree on the
// live_*.json fixtures. Coordinates: x × aspect and y, both in units of the picture's height, y down; NaN where a
// joint was not seen. Lengths are in torsos (shoulder midpoint to hip midpoint) measured while still in the starting
// position. The thresholds are product defaults chosen on synthetic movers, to be checked on real people.
// Foundation only.

import Foundation

enum LiveParams {
    static let readyHoldS = 2.0
    static let readyStillTorso = 0.08
    static let readyMinFrames = 8
    static let readyGapS = 0.5
    static let seatedRatio = 0.45
    static let standingRatio = 0.62
    static let seatedAnkleRatio = 1.3
    static let standingAnkleRatio = 1.6
    static let uprightTorso = 0.85
    static let uprightDeg = 30.0
    static let standTopTorso = 0.03
    static let standDownTorso = 0.1
    static let standWindowS = 1.2
    static let handsLowTorso = -0.1
    static let handsLowS = 0.3
    static let tugAwayTorso = 2.0
    static let crossFrames = 2
    static let stepTorso = 0.25
    static let stepFrames = 2
    static let balanceSettleS = 0.4
    static let kneeTarget = 0.55
    static let kneeReset = 0.25
    static let curlTop = 0.5
    static let curlBottom = 0.8
    static let fallHipRatio = 0.45
    static let fallLeanDeg = 65.0
    static let fallLeanHipRatio = 0.75
    static let fallFlatHipRatio = 0.7
    static let fallFlatShoulderRatio = 1.2
    static let fallS = 1.0
    static let fallDropSpeed = 1.5
    static let fallLostS = 2.0
}

/// COCO-17 joint indices (YOLO pose order); left / right are the person's own.
enum LJ {
    static let nose = 0, lShoulder = 5, rShoulder = 6, lElbow = 7, rElbow = 8, lWrist = 9, rWrist = 10
    static let lHip = 11, rHip = 12, lKnee = 13, rKnee = 14, lAnkle = 15, rAnkle = 16
    static let count = 17
}

/// One live frame: seconds and 17 points (x × aspect, y; NaN unseen).
struct LiveFrame: Sendable {
    var t: Double
    var j: [Vec2]
}

enum LivePosture: String, Sendable { case seated, standing }

enum Live {
    static func pt(_ j: [Vec2], _ i: Int) -> Vec2? {
        guard i < j.count else { return nil }
        let p = j[i]
        return p.x.isNaN || p.y.isNaN ? nil : p
    }

    static func mid(_ a: Vec2?, _ b: Vec2?) -> Vec2? {
        if let a, let b { return Vec2((a.x + b.x) / 2, (a.y + b.y) / 2) }
        return a ?? b
    }

    static func hips(_ j: [Vec2]) -> Vec2? { mid(pt(j, LJ.lHip), pt(j, LJ.rHip)) }
    static func shoulders(_ j: [Vec2]) -> Vec2? { mid(pt(j, LJ.lShoulder), pt(j, LJ.rShoulder)) }
    static func knees(_ j: [Vec2]) -> Vec2? { mid(pt(j, LJ.lKnee), pt(j, LJ.rKnee)) }
    static func ankles(_ j: [Vec2]) -> Vec2? { mid(pt(j, LJ.lAnkle), pt(j, LJ.rAnkle)) }

    static func dist(_ a: Vec2, _ b: Vec2) -> Double { hypot(a.x - b.x, a.y - b.y) }

    static func torso(_ j: [Vec2]) -> Double {
        guard let s = shoulders(j), let h = hips(j) else { return .nan }
        return dist(s, h)
    }

    /// The trunk's angle from upright in the picture (0 = upright), NaN when unseen.
    static func leanDeg(_ j: [Vec2]) -> Double {
        guard let s = shoulders(j), let h = hips(j) else { return .nan }
        let dx = s.x - h.x, dy = h.y - s.y
        return atan2(abs(dx), dy) * 180 / .pi
    }

    static func median(_ xs: [Double]) -> Double {
        let v = xs.filter { !$0.isNaN }.sorted()
        guard !v.isEmpty else { return .nan }
        let n = v.count
        return n % 2 == 1 ? v[n / 2] : (v[n / 2 - 1] + v[n / 2]) / 2
    }

    /// (uses the knees, ratio) or nil: (knee − hip) or, with the knees unseen, (ankle − hip) height over the torso.
    static func postureRatio(_ j: [Vec2], ref: Double) -> (knee: Bool, value: Double)? {
        guard let h = hips(j), ref > 0 else { return nil }
        if let k = knees(j) { return (true, (k.y - h.y) / ref) }
        if let a = ankles(j) { return (false, (a.y - h.y) / ref) }
        return nil
    }

    /// Calibration: the median ankle x while standing still on a line (toes touching the start line; heels on the
    /// end line).
    static func standPlace(_ frames: [LiveFrame]) -> Double {
        median(frames.compactMap { ankles($0.j)?.x })
    }
}

/// Seated or standing, with hysteresis (nil until one is clear).
final class LivePostureTracker {
    let ref: Double
    var state: LivePosture?

    init(ref: Double) { self.ref = ref }

    @discardableResult
    func update(_ j: [Vec2]) -> LivePosture? {
        guard let r = Live.postureRatio(j, ref: ref) else { return state }
        let lo = r.knee ? LiveParams.seatedRatio : LiveParams.seatedAnkleRatio
        let hi = r.knee ? LiveParams.standingRatio : LiveParams.standingAnkleRatio
        if state != .standing && r.value > hi {
            state = .standing
        } else if state != .seated && r.value < lo {
            state = .seated
        }
        return state
    }

    /// Standing, upright: the torso back to its seated length and within uprightDeg of vertical.
    func fullStand(_ j: [Vec2]) -> Bool {
        guard state == .standing else { return false }
        let t = Live.torso(j), a = Live.leanDeg(j)
        return !t.isNaN && t >= LiveParams.uprightTorso * ref && !a.isNaN && a <= LiveParams.uprightDeg
    }
}

/// The starting position (seated, standing or either) held still for readyHoldS. Gives the reference torso length
/// (the median over the hold) and the hips' place.
final class LiveReady {
    let want: LivePosture?
    private var win: [(t: Double, h: Vec2, s: Vec2, tl: Double)] = []
    private(set) var readyAt: Double?
    private(set) var ref = Double.nan
    private(set) var hips: Vec2?

    init(_ posture: LivePosture?) { want = posture }

    @discardableResult
    func update(_ t: Double, _ j: [Vec2]) -> Bool {
        if readyAt != nil { return true }
        let tl = Live.torso(j)
        guard let h = Live.hips(j), let s = Live.shoulders(j), tl > 0 else {
            // A missed frame or two is fine; half a second unseen starts again
            if let last = win.last, t - last.t > LiveParams.readyGapS { win = [] }
            return false
        }
        if let last = win.last, t - last.t > LiveParams.readyGapS { win = [] }
        win.append((t, h, s, tl))
        while let first = win.first, t - first.t > LiveParams.readyHoldS { win.removeFirst() }
        guard win.count >= LiveParams.readyMinFrames, let first = win.first, t - first.t >= LiveParams.readyHoldS * 0.9 else {
            return false
        }
        let r = Live.median(win.map { $0.tl })
        let n = Double(win.count)
        let hx = win.reduce(0.0) { $0 + $1.h.x } / n
        let hy = win.reduce(0.0) { $0 + $1.h.y } / n
        let sx = win.reduce(0.0) { $0 + $1.s.x } / n
        let sy = win.reduce(0.0) { $0 + $1.s.y } / n
        let lim = LiveParams.readyStillTorso * r
        for w in win where Live.dist(w.h, Vec2(hx, hy)) > lim || Live.dist(w.s, Vec2(sx, sy)) > lim {
            return false
        }
        if let want {
            let post = LivePostureTracker(ref: r)
            post.update(j)
            if post.state != want { return false }
        }
        readyAt = t
        ref = r
        hips = Vec2(hx, hy)
        return true
    }
}

/// Counts full stands from seated (five-times or 30 seconds), and whether the arms helped. A stand counts once the
/// person is up and upright; its time is then moved to when the hips reached the top (the first frame within
/// standTopTorso of their highest point before they start down again, or standWindowS later), which is when a
/// helper's timer stops after the fifth stand (SPPB: fully straightened).
final class LiveStands {
    let ref: Double
    let target: Int?
    private let post: LivePostureTracker
    private(set) var times: [Double] = []
    private var armed = false
    private var pending: (counted: Double, track: [(Double, Double)], top: Double)?
    private var rise: [(Double, Double)] = []
    private var lowSince: Double?
    private(set) var armsUsedAt: Double?
    private(set) var doneAt: Double?

    init(ref: Double, target: Int?) {
        self.ref = ref
        self.target = target
        post = LivePostureTracker(ref: ref)
    }

    var state: LivePosture? { post.state }

    private func settle() {
        guard let p = pending else { return }
        pending = nil
        var when = p.counted
        for (t, y) in p.track where y <= p.top + LiveParams.standTopTorso * ref {
            when = t
            break
        }
        times.append(when)
        if let target, times.count >= target, doneAt == nil { doneAt = when }
    }

    func update(_ t: Double, _ j: [Vec2]) {
        let state = post.update(j)
        var h = Live.hips(j)
        if pending != nil {
            if let h {
                pending!.track.append((t, h.y))
                pending!.top = min(pending!.top, h.y)
            }
            let goingDown = h.map { $0.y > pending!.top + LiveParams.standDownTorso * ref } ?? false
            if goingDown || state == .seated || t - pending!.counted >= LiveParams.standWindowS { settle() }
        }
        if state == .seated {
            armed = true
        } else if armed && post.fullStand(j) && pending == nil {
            armed = false
            // Look back to the start of the rise for frames already at the top
            let ys = rise.map { $0.1 } + (h.map { [$0.y] } ?? [])
            pending = (t, rise, ys.min() ?? .infinity)
            if let h { pending!.track.append((t, h.y)) }
        }
        // The rise since the person was last seated (for the look-back)
        if state == .seated {
            rise = []
        } else if let h {
            rise.append((t, h.y))
        }
        // The arms: crossed on the chest, the wrists stay well above the hips
        h = Live.hips(j)
        var low = false
        if let h, state != .seated {
            for w in [Live.pt(j, LJ.lWrist), Live.pt(j, LJ.rWrist)] {
                if let w, w.y >= h.y + LiveParams.handsLowTorso * ref { low = true }
            }
        }
        if low {
            if lowSince == nil { lowSince = t }
            if let since = lowSince, t - since >= LiveParams.handsLowS, armsUsedAt == nil { armsUsedAt = t }
        } else {
            lowSince = nil
        }
    }
}

/// TUG: seated at the chair (from Ready) → up → away → seated again. The end is when the hips came to rest on the
/// seat (STEADI: sits down): once seated, the first frame within standTopTorso of the hips' lowest point over the
/// next standWindowS (or until they rise again).
final class LiveTUG {
    let ref: Double
    let chair: Vec2
    private let post: LivePostureTracker
    private(set) var roseAt: Double?
    private(set) var awayAt: Double?
    private var sitting: (start: Double, track: [(Double, Double)], low: Double)?
    private(set) var endAt: Double?

    init(ref: Double, chairHips: Vec2) {
        self.ref = ref
        chair = chairHips
        post = LivePostureTracker(ref: ref)
        post.state = .seated
    }

    func update(_ t: Double, _ j: [Vec2]) {
        if endAt != nil { return }
        let state = post.update(j)
        let h = Live.hips(j)
        if roseAt == nil && state == .standing { roseAt = t }
        if roseAt != nil, awayAt == nil, let h, abs(h.x - chair.x) > LiveParams.tugAwayTorso * ref { awayAt = t }
        if sitting != nil {
            if state != .seated {
                sitting = nil
            } else {
                if let h {
                    sitting!.track.append((t, h.y))
                    sitting!.low = max(sitting!.low, h.y)
                }
                if t - sitting!.start >= LiveParams.standWindowS {
                    endAt = sitting!.start
                    for (tt, y) in sitting!.track where y >= sitting!.low - LiveParams.standTopTorso * ref {
                        endAt = tt
                        break
                    }
                }
            }
        } else if awayAt != nil, state == .seated, let h {
            sitting = (t, [(t, h.y)], h.y)
        }
    }
}

/// The first foot passing the end line (its heel past it, as the video measure times the walk), calibrated by
/// standing with the heels on that line: an ankle then is where a walking ankle is when its heel reaches the line.
final class LiveLineCross {
    let endX: Double
    let dir: Double
    private var run = 0
    private var first: Double?
    private(set) var crossAt: Double?

    init(startX: Double, endX: Double) {
        self.endX = endX
        dir = endX >= startX ? 1 : -1
    }

    func update(_ t: Double, _ j: [Vec2]) {
        if crossAt != nil { return }
        var past = false
        for a in [Live.pt(j, LJ.lAnkle), Live.pt(j, LJ.rAnkle)] {
            if let a, (a.x - endX) * dir >= 0 { past = true }
        }
        if past {
            if run == 0 { first = t }
            run += 1
            if run >= LiveParams.crossFrames { crossAt = first }
        } else {
            run = 0
        }
    }
}

/// A balance position from its start: a step (an ankle moving stepTorso) or sitting down ends it.
final class LiveStance {
    let ref: Double
    let start: Double
    private var base: [Int: (sx: Double, sy: Double, n: Int)] = [:]
    private var run = 0
    private var first: Double?
    private(set) var lostAt: Double?
    private let post: LivePostureTracker

    init(ref: Double, start: Double) {
        self.ref = ref
        self.start = start
        post = LivePostureTracker(ref: ref)
        post.state = .standing
    }

    func update(_ t: Double, _ j: [Vec2]) {
        if lostAt != nil || t < start { return }
        if post.update(j) == .seated {
            lostAt = t
            return
        }
        let settle = t < start + LiveParams.balanceSettleS
        var moved = false
        for k in [LJ.lAnkle, LJ.rAnkle] {
            guard let a = Live.pt(j, k) else { continue }
            if settle {
                var s = base[k] ?? (0, 0, 0)
                s.sx += a.x
                s.sy += a.y
                s.n += 1
                base[k] = s
            } else if let s = base[k] {
                if Live.dist(a, Vec2(s.sx / Double(s.n), s.sy / Double(s.n))) > LiveParams.stepTorso * ref { moved = true }
            }
        }
        if moved {
            if run == 0 { first = t }
            run += 1
            if run >= LiveParams.stepFrames { lostAt = first }
        } else {
            run = 0
        }
    }
}

/// 2 min step: right-knee lifts reaching the Senior Fitness Test's target, midway between the kneecap and the hip
/// crest, i.e. half the thigh's height (the video measure's 0.55 with its margin), from the standing Ready.
final class LiveKneeLifts {
    private let knee: Int
    let kneeY: Double
    let hipY: Double
    private var armed = true
    private(set) var times: [Double] = []

    init(readyFrames: [LiveFrame], side: String = "right") {
        knee = side == "left" ? LJ.lKnee : LJ.rKnee
        let hip = side == "left" ? LJ.lHip : LJ.rHip
        kneeY = Live.median(readyFrames.compactMap { Live.pt($0.j, side == "left" ? LJ.lKnee : LJ.rKnee)?.y })
        hipY = Live.median(readyFrames.compactMap { Live.pt($0.j, hip)?.y })
    }

    func update(_ t: Double, _ j: [Vec2]) {
        let thigh = kneeY - hipY
        guard let k = Live.pt(j, knee), thigh > 0 else { return }
        let rise = (kneeY - k.y) / thigh
        if armed && rise >= LiveParams.kneeTarget {
            armed = false
            times.append(t)
        } else if !armed && rise <= LiveParams.kneeReset {
            armed = true
        }
    }
}

/// 30 s arm curl: the wrist coming up to the shoulder (curlTop of the hanging arm's length), counted once until the
/// arm is down again (curlBottom).
final class LiveCurls {
    private let sh: Int, wr: Int
    let arm: Double
    private var armed = true
    private(set) var times: [Double] = []

    init(readyFrames: [LiveFrame], side: String = "right") {
        let left = side == "left"
        sh = left ? LJ.lShoulder : LJ.rShoulder
        wr = left ? LJ.lWrist : LJ.rWrist
        let el = left ? LJ.lElbow : LJ.rElbow
        var lengths: [Double] = []
        for f in readyFrames {
            if let s = Live.pt(f.j, sh), let e = Live.pt(f.j, el), let w = Live.pt(f.j, wr) {
                lengths.append(Live.dist(s, e) + Live.dist(e, w))
            }
        }
        arm = Live.median(lengths)
    }

    func update(_ t: Double, _ j: [Vec2]) {
        guard let s = Live.pt(j, sh), let w = Live.pt(j, wr), arm > 0 else { return }
        let d = Live.dist(s, w) / arm
        if armed && d <= LiveParams.curlTop {
            armed = false
            times.append(t)
        } else if !armed && d >= LiveParams.curlBottom {
            armed = true
        }
    }
}

/// Someone may have fallen: for fallS, the hips near the floor (within fallHipRatio torsos of the ankles' height),
/// or the trunk lying (past fallLeanDeg) with the hips low, or the body lying along the line of sight (shoulders and
/// hips both low); or the person gone for fallLostS right after the hips dropped fast.
final class LiveFall {
    let ref: Double
    private var since: Double?
    private(set) var alarmAt: Double?
    private var last: (t: Double, y: Double)?
    private var dropSpeed = 0.0
    private var lostSince: Double?

    init(ref: Double) { self.ref = ref }

    func update(_ t: Double, _ j: [Vec2]) {
        if alarmAt != nil { return }
        let a = Live.ankles(j)
        guard let h = Live.hips(j) else {
            if lostSince == nil { lostSince = t }
            if let lost = lostSince, dropSpeed >= LiveParams.fallDropSpeed, t - lost >= LiveParams.fallLostS { alarmAt = t }
            return
        }
        lostSince = nil
        if let last, t > last.t {
            let v = (h.y - last.y) / (t - last.t) / ref
            dropSpeed = max(v, dropSpeed * 0.5)
        }
        last = (t, h.y)
        var low = false
        if let a {
            let gap = (a.y - h.y) / ref
            let lean = Live.leanDeg(j)
            // Lying along the line of sight looks short rather than flat: the shoulders end up little higher than
            // the hips (seated, even leaning far forward, the hips stay a torso above the ankles)
            let flat = Live.shoulders(j).map { (a.y - $0.y) / ref < LiveParams.fallFlatShoulderRatio } ?? false
            low = gap < LiveParams.fallHipRatio
                || (!lean.isNaN && lean > LiveParams.fallLeanDeg && gap < LiveParams.fallLeanHipRatio)
                || (flat && gap < LiveParams.fallFlatHipRatio)
        }
        if low {
            if since == nil { since = t }
            if let since, t - since >= LiveParams.fallS { alarmAt = t }
        } else {
            since = nil
        }
    }
}

// MARK: - replay (the parity fixtures run each detector the way the app does)

struct LiveCall: Sendable {
    var detector: String
    var posture: LivePosture?
    var readyUntil = 1e9
    var start = -1e9
    var end = 1e9
    var target: Int?
    var windows: [Double] = []
    var length = 10.0
    var side = "right"
}

struct LiveReplayResult: Encodable {
    var ready_at: Double?
    var ref: Double?
    var hips: [Double]?
    var times: [Double]?
    var done_at: Double?
    var arms_used_at: Double?
    var rose_at: Double?
    var away_at: Double?
    var end_at: Double?
    var start_x: Double?
    var end_x: Double?
    var cross_at: Double?
    var lost: [Double?]?
    var alarm_at: Double?
}

enum LiveReplay {
    static func finite(_ x: Double) -> Double? { x.isFinite ? x : nil }

    static func run(_ call: LiveCall, frames: [LiveFrame], calib: [LiveFrame] = []) -> LiveReplayResult {
        let r = LiveReady(call.posture)
        for f in frames {
            if f.t > call.readyUntil { break }
            if r.update(f.t, f.j) { break }
        }
        var out = LiveReplayResult(ready_at: r.readyAt, ref: finite(r.ref), hips: r.hips.map { [$0.x, $0.y] })
        let run = frames.filter { call.start <= $0.t && $0.t <= call.end }
        let before = frames.filter { $0.t < call.readyUntil }
        switch call.detector {
        case "stands":
            let d = LiveStands(ref: r.ref, target: call.target)
            for f in run { d.update(f.t, f.j) }
            out.times = d.times
            out.done_at = d.doneAt
            out.arms_used_at = d.armsUsedAt
        case "tug":
            let d = LiveTUG(ref: r.ref, chairHips: r.hips ?? Vec2(.nan, .nan))
            for f in run { d.update(f.t, f.j) }
            out.rose_at = d.roseAt
            out.away_at = d.awayAt
            out.end_at = d.endAt
        case "walk":
            let sx = Live.standPlace(before), ex = Live.standPlace(calib)
            let d = LiveLineCross(startX: sx, endX: ex)
            for f in run { d.update(f.t, f.j) }
            out.start_x = finite(sx)
            out.end_x = finite(ex)
            out.cross_at = d.crossAt
        case "stance":
            var lost: [Double?] = []
            for w in call.windows {
                let d = LiveStance(ref: r.ref, start: w)
                for f in frames where w <= f.t && f.t <= w + call.length { d.update(f.t, f.j) }
                lost.append(d.lostAt)
            }
            out.lost = lost
        case "knees":
            let d = LiveKneeLifts(readyFrames: before, side: call.side)
            for f in run { d.update(f.t, f.j) }
            out.times = d.times
        case "curls":
            let d = LiveCurls(readyFrames: before, side: call.side)
            for f in run { d.update(f.t, f.j) }
            out.times = d.times
        case "fall":
            let d = LiveFall(ref: r.ref)
            for f in run { d.update(f.t, f.j) }
            out.alarm_at = d.alarmAt
        default:
            break
        }
        return out
    }
}
