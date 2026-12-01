// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// From 3D keypoints to the signals of the exercise measures (ExerciseMeasureCatalog.swift): the head's turn, nod, tilt
// and glide, each arm's raise, draw-back, elbow bend, shoulder turn and lift, the trunk's lean, bend and twist — one
// value per analysed frame. Foundation only; checked on Linux on synthetic people with known angles, seen by cameras
// that are tilted, turned and off to one side (Checks/linux/exercise_measures_main.swift).
//
// Frames of reference. No gravity and no camera direction is used: everything is measured on the person's own body,
// so the phone may lean and the person need not face it squarely.
//   The trunk, per frame: v from the middle of the hips to the middle of the shoulders, u towards the person's left
//   (the shoulder line, at right angles to v: the head and the arms hang from the shoulder girdle, so a twist of the
//   shoulders against the hips must not read as a turn of the head), w = u × v out of the chest.
//   The head: its side-to-side axis from the right ear to the left ear, its forward axis from the middle of the ears
//   to the nose (at right angles to the ear axis).
//   - The head's turn, nod, tilt and glide are read in the trunk's frame of the same instant: turning the whole body
//     is not a turn of the neck.
//   - The arms are read in the trunk's frame of the same instant too.
//   - The trunk's lean and bend need something that does not move with the trunk: the trunk's own frame at the start
//     position (the moment before the exercise begins), which stands in for the room. The phone is on a stand, so the
//     camera's frame is the room's. The twist is the shoulder line against the hip line, about the trunk's axis.
//
// Start-relative signals (everything of the head and the trunk, the shoulder's turn and lift) are reported as the
// change from the start position, because the keypoints' own zero is not an anatomical zero: the line from the ears
// to the nose is not "straight ahead", and a hip-to-shoulder line is not a spine. The arm's raise, its draw-back and
// the elbow's bend have a natural zero (the arm hanging, the elbow straight) and are reported as they are.

import Foundation

typealias EVec = SIMD3<Double>

/// Small vector helpers for the exercise measures.
enum EV {
    static let nan = EVec(.nan, .nan, .nan)
    static func finite(_ a: EVec) -> Bool { a.x.isFinite && a.y.isFinite && a.z.isFinite }
    static func dot(_ a: EVec, _ b: EVec) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
    static func cross(_ a: EVec, _ b: EVec) -> EVec {
        EVec(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }
    static func norm(_ a: EVec) -> Double { dot(a, a).squareRoot() }
    static func unit(_ a: EVec) -> EVec {
        let n = norm(a)
        return n > 1e-9 && n.isFinite ? a * (1 / n) : nan
    }
    static func degrees(_ radians: Double) -> Double { radians * 180 / Double.pi }
    /// The angle between two vectors, 0 … 180°.
    static func angle(_ a: EVec, _ b: EVec) -> Double {
        let na = norm(a), nb = norm(b)
        guard na > 1e-9, nb > 1e-9 else { return .nan }
        return degrees(acos(max(-1, min(1, dot(a, b) / (na * nb)))))
    }
    /// `a` without its part along the unit vector `axis`.
    static func reject(_ a: EVec, from axis: EVec) -> EVec { a - axis * dot(a, axis) }

    static func median(_ values: [Double]) -> Double? {
        let v = values.filter { $0.isFinite }.sorted()
        guard !v.isEmpty else { return nil }
        return v.count % 2 == 1 ? v[v.count / 2] : (v[v.count / 2 - 1] + v[v.count / 2]) / 2
    }
}

/// The keypoints the measures read, of the one tracked person: metres, in the camera's frame (x right, y down, z away
/// from the camera). A point that was not tracked in a frame is NaN.
struct ExercisePoseSeries: Sendable {
    enum Joint: Int, CaseIterable, Sendable {
        case nose, leftEar, rightEar, leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
        case leftHip, rightHip
        /// The tips of the shoulders (surface points): they rise in a shrug. Optional: NaN where there are none.
        case leftAcromion, rightAcromion
    }

    /// Seconds of the video, rising.
    var times: [Double]
    /// Joint (its rawValue) → one point per frame.
    var points: [[EVec]]

    var count: Int { times.count }
    subscript(_ joint: Joint) -> [EVec] { points[joint.rawValue] }

    init(times: [Double], points: [[EVec]]) {
        precondition(points.count == Joint.allCases.count && points.allSatisfy { $0.count == times.count })
        self.times = times
        self.points = points
    }

    /// The typical time between frames (seconds), or nil with fewer than two.
    var frameInterval: Double? {
        var steps: [Double] = []
        if count > 1 {
            for i in 1..<count where times[i] > times[i - 1] { steps.append(times[i] - times[i - 1]) }
        }
        return EV.median(steps)
    }
}

/// The trunk's own frame in one video frame.
struct TrunkFrame: Sendable {
    /// Towards the person's left, towards the head, out of the chest (unit vectors, in the camera's frame).
    var u: EVec, v: EVec, w: EVec
    var shoulders: EVec, hips: EVec
}

/// A frame that stays with the room while the trunk moves: the trunk's frame at the start position.
struct StartFrame: Sendable {
    var u: EVec, v: EVec, w: EVec
}

struct ExerciseKinematics: Sendable {
    typealias Joint = ExercisePoseSeries.Joint

    let series: ExercisePoseSeries
    /// The trunk's frame per video frame (nil where the shoulders or the hips were not tracked).
    let trunk: [TrunkFrame?]
    /// Seconds over which a signal is smoothed unless the caller says otherwise (single-frame spikes out, then a moving
    /// average). The analysis smooths over a sixteenth of a demonstration: a slow neck turn over about 0.4 s (its peak
    /// loses about 1%), quick punches not at all.
    static let smoothSeconds = 0.15
    /// A gap in a signal up to this long is bridged (linear), longer ones stay gaps.
    static let maxGap = 0.3
    /// The elbow must be bent at least this much for the forearm to show the shoulder's turn.
    static let minElbowForTurn = 40.0

    init(_ series: ExercisePoseSeries) {
        self.series = series
        var frames: [TrunkFrame?] = []
        frames.reserveCapacity(series.count)
        let ls = series[.leftShoulder], rs = series[.rightShoulder], lh = series[.leftHip], rh = series[.rightHip]
        for i in 0..<series.count {
            guard EV.finite(ls[i]), EV.finite(rs[i]), EV.finite(lh[i]), EV.finite(rh[i]) else { frames.append(nil); continue }
            let shoulders = (ls[i] + rs[i]) * 0.5, hips = (lh[i] + rh[i]) * 0.5
            let v = EV.unit(shoulders - hips)
            let u = EV.unit(EV.reject(ls[i] - rs[i], from: v))
            let w = EV.cross(u, v)
            guard EV.finite(u), EV.finite(v), EV.finite(w) else { frames.append(nil); continue }
            frames.append(TrunkFrame(u: u, v: v, w: w, shoulders: shoulders, hips: hips))
        }
        trunk = frames
    }

    // MARK: the start position

    /// The trunk's frame over the frames of [from, to] (the start position), or nil with fewer than three.
    func startFrame(from: Double, to: Double) -> StartFrame? {
        var u = EVec(0, 0, 0), v = EVec(0, 0, 0), n = 0
        for i in 0..<series.count where series.times[i] >= from && series.times[i] <= to {
            guard let f = trunk[i] else { continue }
            u += f.u; v += f.v; n += 1
        }
        guard n >= 3 else { return nil }
        let vn = EV.unit(v)
        let un = EV.unit(EV.reject(u, from: vn))
        let wn = EV.cross(un, vn)
        guard EV.finite(un), EV.finite(vn), EV.finite(wn) else { return nil }
        return StartFrame(u: un, v: vn, w: wn)
    }

    // MARK: signals

    /// One signal of a measure, smoothed, one value per frame (NaN where it cannot be read).
    /// `second`: the right arm (two-armed measures); ignored otherwise. `start`: the start position's frame, needed by
    /// the trunk's lean and bend (NaN throughout without it). `seconds`: how long to smooth over.
    func signal(_ kind: ExerciseMeasureKind, second: Bool = false, start: StartFrame? = nil,
                seconds: Double = ExerciseKinematics.smoothSeconds) -> [Double] {
        Self.smooth(raw(kind, second: second, start: start), times: series.times, interval: series.frameInterval, seconds: seconds)
    }

    /// The same signal as it is read frame by frame, unsmoothed (for estimating the tracking's jitter).
    func raw(_ kind: ExerciseMeasureKind, second: Bool = false, start: StartFrame? = nil) -> [Double] {
        (0..<series.count).map { i in
            guard let f = trunk[i] else { return .nan }
            return value(kind, second: second, frame: i, trunk: f, start: start)
        }
    }

    /// The frame-to-frame jitter of an unsmoothed signal over [from, to], as a standard deviation: from its second
    /// differences (a smooth movement has next to none; independent noise of deviation σ gives them √6 σ), by their
    /// median, so a few jumps do not decide it. Nil with fewer than eight frames in a row.
    static func jitter(_ x: [Double], times: [Double], from: Double, to: Double) -> Double? {
        var d: [Double] = []
        if x.count >= 3 {
            for i in 1..<(x.count - 1) where times[i] >= from && times[i] <= to {
                let a = x[i - 1], b = x[i], c = x[i + 1]
                if a.isFinite && b.isFinite && c.isFinite { d.append(abs(a - 2 * b + c)) }
            }
        }
        guard d.count >= 6, let m = EV.median(d) else { return nil }
        return 1.4826 * m / 6.0.squareRoot()
    }

    private func value(_ kind: ExerciseMeasureKind, second: Bool, frame i: Int, trunk f: TrunkFrame, start: StartFrame?) -> Double {
        switch kind {
        case .headTurn, .headNod, .headTilt, .headGlide:
            let nose = series[.nose][i], le = series[.leftEar][i], re = series[.rightEar][i]
            guard EV.finite(nose), EV.finite(le), EV.finite(re) else { return .nan }
            let ears = (le + re) * 0.5
            let side = EV.unit(le - re)                              // the head's own left
            let forward = EV.unit(EV.reject(nose - ears, from: side))
            guard EV.finite(side), EV.finite(forward) else { return .nan }
            switch kind {
            case .headTurn:
                // Positive: the face turned to the person's left.
                return EV.degrees(atan2(EV.dot(forward, f.u), EV.dot(forward, f.w)))
            case .headNod:
                // Positive: the face tipped up.
                return EV.degrees(asin(max(-1, min(1, EV.dot(forward, f.v)))))
            case .headTilt:
                // Positive: the left ear towards the left shoulder.
                return EV.degrees(asin(max(-1, min(1, -EV.dot(side, f.v)))))
            default:
                // Positive: the head in front of the shoulders (centimetres).
                return EV.dot(ears - f.shoulders, f.w) * 100
            }
        case .armRaise, .armBack, .elbowBend, .shoulderTurn:
            let s = series[second ? .rightShoulder : .leftShoulder][i], e = series[second ? .rightElbow : .leftElbow][i]
            guard EV.finite(s), EV.finite(e) else { return .nan }
            let upper = e - s
            switch kind {
            case .armRaise:
                // From hanging along the trunk (0°) to overhead (180°).
                return EV.angle(upper, f.v * -1)
            case .armBack:
                // How far behind the trunk's side line the upper arm points (0 when it hangs or is in front).
                let swing = EV.degrees(atan2(EV.dot(upper, f.w), -EV.dot(upper, f.v)))
                return max(0, -swing)
            default:
                let wrist = series[second ? .rightWrist : .leftWrist][i]
                guard EV.finite(wrist) else { return .nan }
                let bend = 180 - EV.angle(s - e, wrist - e)
                if kind == .elbowBend { return bend }
                // The forearm's direction about the upper arm, read against the chest's forward direction (or, with
                // the arm pointing forward, against the trunk's upward one). Positive: the forearm turned outwards.
                guard bend.isFinite, bend >= Self.minElbowForTurn else { return .nan }
                let axis = EV.unit(upper)
                let fore = EV.reject(wrist - e, from: axis)
                var zero = EV.reject(f.w, from: axis)
                if EV.norm(zero) < 0.35 { zero = EV.reject(f.v, from: axis) }
                let r1 = EV.unit(zero), r2 = EV.cross(axis, EV.unit(zero))
                guard EV.finite(r1), EV.finite(r2), EV.norm(fore) > 1e-6 else { return .nan }
                let turn = EV.degrees(atan2(EV.dot(fore, r2), EV.dot(fore, r1)))
                return second ? turn : -turn
            }
        case .shoulderLift:
            // The shoulder's tip above the hips along the trunk (centimetres); the shoulder joint where no tip is tracked.
            var p = series[second ? .rightAcromion : .leftAcromion][i]
            if !EV.finite(p) { p = series[second ? .rightShoulder : .leftShoulder][i] }
            guard EV.finite(p) else { return .nan }
            return EV.dot(p - f.hips, f.v) * 100
        case .trunkLean:
            // Positive: leaning forward from the start position.
            guard let start else { return .nan }
            return EV.degrees(atan2(EV.dot(f.v, start.w), EV.dot(f.v, start.v)))
        case .trunkBend:
            // Positive: bending to the person's left.
            guard let start else { return .nan }
            return EV.degrees(atan2(EV.dot(f.v, start.u), EV.dot(f.v, start.v)))
        case .trunkTwist:
            // The shoulder line against the hip line, about the trunk's axis. Positive: the chest turned to the left.
            let ls = series[.leftShoulder][i], rs = series[.rightShoulder][i], lh = series[.leftHip][i], rh = series[.rightHip][i]
            let shoulders = EV.reject(ls - rs, from: f.v), hips = EV.reject(lh - rh, from: f.v)
            guard EV.norm(shoulders) > 1e-6, EV.norm(hips) > 1e-6 else { return .nan }
            return EV.degrees(atan2(EV.dot(EV.cross(hips, shoulders), f.v), EV.dot(hips, shoulders)))
        }
    }

    // MARK: smoothing

    /// Frames on each side of a frame in the moving average over `seconds` (at most ten).
    static func smoothHalfWidth(interval: Double?, seconds: Double) -> Int {
        guard let dt = interval, dt > 0 else { return 1 }
        return max(0, min(Int((seconds / dt / 2).rounded()), 10))
    }

    /// Short gaps bridged, single-frame spikes removed, then a moving average over about `seconds`. Long gaps stay
    /// gaps. A spike is a frame far from the median of itself and its two neighbours — further than six times the
    /// signal's own frame-to-frame jitter — so the sharp peak of a quick, real movement is kept.
    static func smooth(_ x: [Double], times: [Double], interval: Double?, seconds: Double = ExerciseKinematics.smoothSeconds) -> [Double] {
        let n = x.count
        guard n >= 3 else { return x }
        // Bridge short gaps.
        var filled = x
        var i = 0
        while i < n {
            if filled[i].isFinite { i += 1; continue }
            var j = i
            while j < n && !filled[j].isFinite { j += 1 }
            if i > 0, j < n, times[j] - times[i - 1] <= maxGap, times[j] > times[i - 1] {
                let a = filled[i - 1], b = filled[j], t0 = times[i - 1], t1 = times[j]
                for k in i..<j { filled[k] = a + (b - a) * (times[k] - t0) / (t1 - t0) }
            }
            i = j
        }
        // Spikes.
        let bar = 6 * (jitter(filled, times: times, from: -.infinity, to: .infinity) ?? 0)
        var med = filled
        for k in 1..<(n - 1) where filled[k - 1].isFinite && filled[k].isFinite && filled[k + 1].isFinite {
            let a = filled[k - 1], b = filled[k], c = filled[k + 1]
            let m = max(min(a, b), min(max(a, b), c))
            if abs(b - m) > bar { med[k] = m }
        }
        // A moving average over an odd number of frames.
        let half = smoothHalfWidth(interval: interval, seconds: seconds)
        guard half > 0 else { return med }
        var out = med
        for k in 0..<n where med[k].isFinite {
            var sum = 0.0, m = 0
            for j in max(0, k - half)...min(n - 1, k + half) where med[j].isFinite { sum += med[j]; m += 1 }
            out[k] = sum / Double(m)
        }
        return out
    }
}
