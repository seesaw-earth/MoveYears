// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Video estimates for the neurological movement tests — EXPERIMENTAL, not validated on real recordings. Mirrors
// Research/elder-assessment/elder/neuro.py; Tests/AssessmentKitTests checks the two agree number for number.
//
// Recorded for the doctor and never scored: the numbers describe the movement (how far, how fast, how regular, how
// it changed over the task); none is compared with a cut-off, and no clinical scale (MDS-UPDRS, SARA, TETRAS) is
// computed. Every threshold in NeuroParams is an engineering prior.
//
//   armExam     – arm drift (arms held out, palms up, eyes closed): how far each wrist sank and how far each palm
//                 turned down; finger-to-nose with each arm: touches, time per touch, closest approach, jitter
//   handMoves   – finger tapping, opening and closing the hand, turning it (pronation–supination), each hand: count,
//                 rate, size, how the size changed from the first to the last third, rhythm, hesitations (from the 21
//                 hand points of Apple Vision, 2D)
//   footMoves   – toe tapping and leg lifts, each side, seated: the same measures
//   tandemWalk  – heel-to-toe walking: steps, the gap from the front heel to the back toe, sideways placement
//   heelToeWalk – walking on the toes, then on the heels: how high each heel (or forefoot) stayed off the floor
//
// Protocol sources: pronator drift (arms at 90°, palms up, eyes closed, 20–30 s); finger-to-nose (BARS, SARA);
// finger tapping, hand movements, pronation–supination, toe tapping and leg agility as tasks of the neurological
// examination, analysed from video as in Li 2018 and Islam 2023; tandem walking: correct heel-to-toe steps out of 10
// (Cohen 2018; FGA item 7); heel and toe walking (Metro North telehealth neurological examination). Foundation only.

import Foundation

enum NeuroParams {
    static let cycleGapS = 0.2
    static let cycleCoverage = 0.6
    static let cycleProminence = 0.3
    static let cycleMinSeparationS = 0.12
    static let cycleSmoothS = 0.05
    static let hesitationRatio = 2.0
    static let driftRef = (1.0, 3.0)
    static let driftEndS = 3.0
    static let driftRaised = -0.35
    static let noseSmoothS = 0.10
    static let noseMinSeparationS = 0.4
    static let noseProminence = 0.4
    static let noseApproachShare = 0.6
    static let noseJitterHalfS = 0.15
    static let tapFloorPct = 8.0
    static let turnFloorDeg = 15.0
    static let toeFloorM = 0.01
    static let legFloorM = 0.02
    static let legFloor2D = 0.04
    static let tandemSwingSpeed = 0.25
    static let tandemGapM = 0.05
    static let tandemLateralM = 0.08
    static let tandemSideStepM = 0.12
    static let tandemMaxSteps = 10
    static let heelToeStillSpeed = 0.15
}

/// A part of a test the app timed: its task ("drift", "finger_nose", "finger_tap", "open_close", "pron_sup",
/// "toe_tap", "leg_agility", "toe_walk", "heel_walk"), the side ("left", "right", "both") and when (seconds into the
/// video, and how long it was planned to last or lasted).
struct TaskWindow: Codable, Hashable, Sendable {
    var task: String
    var side: String?
    var start: Double
    var planned: Double
}

// MARK: - results (JSON keys = the Python reference's)

/// A repetitive movement: count, rate, size (in `unit`), the change in size from the first to the last third (%),
/// the intervals' coefficient of variation and the hesitations.
struct CycleStats: Codable, Hashable, Sendable {
    var flags: [String] = []
    var count: Int?
    var rate_hz: Double?
    var size: Double?
    var size_change_pct: Double?
    var interval_cv: Double?
    var hesitations: Int?
    var task: String?
    var side: String?
    /// "pct_palm" (× palm length), "deg", "cm" or "pct_shin".
    var unit: String?
}

struct DriftSide: Codable, Hashable, Sendable {
    var flags: [String] = []
    /// How far the wrist sank over the hold, in shoulder widths (%) and, in 3D, cm (negative: it rose).
    var drop_pct: Double?
    var drop_cm: Double?
    /// How far the palm turned down (pronation, degrees; 3D only).
    var pronation_deg: Double?
}

struct FingerNoseSide: Codable, Hashable, Sendable {
    var flags: [String] = []
    /// "index", "middle" (fingertip) or "wrist" (2D).
    var point: String?
    var touches: Int?
    var time_per_touch_s: Double?
    var closest_cm: Double?
    var closest_pct: Double?
    var jitter_mm: Double?
    var jitter_pct: Double?
}

struct ArmExamEstimate: Codable, Hashable, Sendable {
    var measure = "arm_exam"
    var ok = false
    var flags: [String] = []
    var params = "v1"
    var drift: [String: DriftSide] = [:]
    var finger_nose: [String: FingerNoseSide] = [:]
}

/// Finger tapping, hand opening–closing, turning (hand points), or toe tapping and leg lifts (body points).
struct MovementTasksEstimate: Codable, Hashable, Sendable {
    var measure: String
    var ok = false
    var flags: [String] = []
    var params = "v1"
    var tasks: [CycleStats] = []
}

struct TandemEstimate: Codable, Hashable, Sendable {
    var measure = "tandem_walk"
    var ok = false
    var flags: [String] = []
    var params = "v1"
    var steps: Int?
    var time_s: Double?
    var gap_cm: Double?
    var largest_gap_cm: Double?
    var sideways_cm: Double?
    var side_steps: Int?
    /// Landings within the video's tolerance of heel to toe and in line (not the standard count).
    var close_steps: Int?
}

struct HeelToeTask: Codable, Hashable, Sendable {
    var task: String
    var flags: [String] = []
    var steps: Int?
    /// Toe walk: each heel's height above its toe; heel walk: each forefoot's above its heel (cm).
    var left_cm: Double?
    var right_cm: Double?
}

struct HeelToeEstimate: Codable, Hashable, Sendable {
    var measure = "heel_toe_walk"
    var ok = false
    var flags: [String] = []
    var params = "v1"
    var tasks: [HeelToeTask] = []
}

private func fin(_ x: Double) -> Double? { x.isFinite ? x : nil }

// MARK: - hand points

typealias Vec2 = SIMD2<Double>

/// Apple Vision's 21 hand points, in the order the analysis uses.
enum HJ: Int, CaseIterable, Sendable {
    case wrist, thumbCMC, thumbMP, thumbIP, thumbTip, indexMCP, indexPIP, indexDIP, indexTip
    case middleMCP, middlePIP, middleDIP, middleTip, ringMCP, ringPIP, ringDIP, ringTip
    case littleMCP, littlePIP, littleDIP, littleTip
    static let count = 21
}

/// Hand points over time: per frame two hands (0 the person's left, 1 their right), 21 points each, (x × aspect, y)
/// in units of the frame height, NaN where missing.
struct HandSeries: Sendable {
    var times: [Double]
    var pts: [[[Vec2]]]
    var count: Int { times.count }
}

// MARK: - analysers

enum NeuroMeasures {
    typealias P = NeuroParams

    private static func window(_ w: TaskWindow) -> (Double, Double) { (w.start, w.start + w.planned) }

    /// A repetitive movement's count together with what it was counted on, for the review's curve: the window's
    /// times, the signal as the count reads it (gaps filled, then smoothed; as far as the analysis got) and the moment
    /// of each movement counted (its peaks). The numbers are `stats`, the same as `cycles` returns.
    struct CycleTrace: Sendable {
        var stats: CycleStats
        var times: [Double] = []
        var values: [Double] = []
        var peaks: [Double] = []
    }

    /// A repetitive movement in x between t0 and t1: its peaks (one per movement) and the troughs between them.
    static func cycles(_ times: [Double], _ x: [Double], _ t0: Double, _ t1: Double, floor: Double,
                       smoothS: Double? = nil) -> CycleStats {
        cycleTrace(times, x, t0, t1, floor: floor, smoothS: smoothS).stats
    }

    /// `cycles`, with the signal it read and the movements it counted.
    static func cycleTrace(_ times: [Double], _ x: [Double], _ t0: Double, _ t1: Double, floor: Double,
                           smoothS: Double? = nil) -> CycleTrace {
        var out = CycleStats()
        let idx = times.indices.filter { t0 <= times[$0] && times[$0] <= t1 }
        guard idx.count >= 10 else { out.flags.append("too_short"); return CycleTrace(stats: out) }
        let ts = idx.map { times[$0] }
        var xs = BM.fillGaps(idx.map { x[$0] }, ts, maxGap: P.cycleGapS)
        let have = xs.filter { !$0.isNaN }.count
        guard Double(have) >= P.cycleCoverage * Double(xs.count) else { out.flags.append("low_coverage"); return CycleTrace(stats: out, times: ts, values: xs) }
        var steps: [Double] = []
        for i in 1..<ts.count where ts[i] > ts[i - 1] { steps.append(ts[i] - ts[i - 1]) }
        let dt = BM.median(steps)
        let fps = dt.isFinite && dt > 0 ? 1 / dt : Double.nan
        guard !fps.isNaN else { out.flags.append("too_short"); return CycleTrace(stats: out, times: ts, values: xs) }
        xs = BM.smooth(xs, BM.oddWindow(smoothS ?? P.cycleSmoothS, fps))
        let range = BM.percentile(xs, 95) - BM.percentile(xs, 5)
        guard range > floor else {
            out.flags.append("no_movement")
            out.count = 0
            return CycleTrace(stats: out, times: ts, values: xs)
        }
        let prom = P.cycleProminence * range
        let peaks = BM.localMaxima(xs, ts, minSeparation: P.cycleMinSeparationS, minProminence: prom)
        let troughs = BM.localMaxima(xs.map { -$0 }, ts, minSeparation: P.cycleMinSeparationS, minProminence: prom)
        // Alternate peaks and troughs: of two of a kind in a row, keep the more extreme (the earlier on a tie).
        let ev = (peaks.map { ($0, 1) } + troughs.map { ($0, -1) }).sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
        var alt: [(Int, Int)] = []
        for (i, kind) in ev {
            if let lastE = alt.last, lastE.1 == kind {
                let j = lastE.0
                if (kind == 1 && xs[i] > xs[j]) || (kind == -1 && xs[i] < xs[j]) { alt[alt.count - 1] = (i, kind) }
                continue
            }
            alt.append((i, kind))
        }
        let pk = alt.indices.filter { alt[$0].1 == 1 }
        out.count = pk.count
        let pt = pk.map { ts[alt[$0].0] }
        guard pk.count >= 2 else { out.flags.append("too_few_movements"); return CycleTrace(stats: out, times: ts, values: xs, peaks: pt) }
        out.rate_hz = fin(Double(pt.count - 1) / (pt[pt.count - 1] - pt[0]))
        var amps: [Double] = []
        for k in pk {
            let nb = [k - 1, k + 1].filter { $0 >= 0 && $0 < alt.count }.map { xs[alt[$0].0] }
            if !nb.isEmpty { amps.append(xs[alt[k].0] - nb.reduce(0, +) / Double(nb.count)) }
        }
        if !amps.isEmpty { out.size = fin(BM.mean(amps)) }
        if amps.count >= 6 {
            let n3 = amps.count / 3
            let first = BM.mean(Array(amps.prefix(n3))), last = BM.mean(Array(amps.suffix(n3)))
            if first > 0 { out.size_change_pct = fin((last - first) / first * 100) }
        }
        let iv = zip(pt.dropFirst(), pt).map { $0 - $1 }
        if iv.count >= 3 {
            out.interval_cv = fin(BM.std(iv) / BM.mean(iv))
            let m = BM.median(iv)
            out.hesitations = iv.filter { $0 > P.hesitationRatio * m }.count
        }
        return CycleTrace(stats: out, times: ts, values: xs, peaks: pt)
    }

    private static func scaled(_ c: CycleStats, _ k: Double) -> CycleStats {
        var c = c
        if let s = c.size { c.size = s * k }
        return c
    }

    /// Savitzky–Golay smoothing (quadratic, 2m + 1 points, even sampling): NaN where the window has a gap.
    static func quadraticFit(_ x: [Double], _ m: Int) -> [Double] {
        let n = x.count
        let den = Double((2 * m + 1) * (4 * m * m + 4 * m - 3))
        let w = (-m...m).map { j in Double(3 * (3 * m * m + 3 * m - 1) - 15 * j * j) / den }
        var out = [Double](repeating: .nan, count: n)
        guard n > 2 * m else { return out }
        for i in m..<(n - m) {
            var acc = 0.0
            var ok = true
            for j in -m...m {
                let v = x[i + j]
                if v.isNaN { ok = false; break }
                acc += w[j + m] * v
            }
            if ok { out[i] = acc }
        }
        return out
    }

    // MARK: arm drift and finger-to-nose

    private static func joint(_ side: String, _ l: AJ, _ r: AJ) -> AJ { side == "left" ? l : r }

    private static func drift(_ b: BodyGeometry, _ side: String, _ t0: Double, _ t1: Double) -> DriftSide {
        let s = b.s, times = s.times
        let sh = b[joint(side, .lShoulder, .rShoulder)], el = b[joint(side, .lElbow, .rElbow)], wr = b[joint(side, .lWrist, .rWrist)]
        var out = DriftSide()
        let a0 = t0 + P.driftRef.0, a1 = t0 + P.driftRef.1, e0 = t1 - P.driftEndS
        let ref = (0..<s.count).filter { a0 <= times[$0] && times[$0] <= a1 && BM.finite(sh[$0]) && BM.finite(wr[$0]) }
        let end = (0..<s.count).filter { e0 <= times[$0] && times[$0] <= t1 && BM.finite(sh[$0]) && BM.finite(wr[$0]) }
        guard ref.count >= 3, end.count >= 3 else { out.flags.append("low_coverage"); return out }
        let arm = BM.median((ref + end).map { BM.norm(wr[$0] - sh[$0]) })
        let ls = b[.lShoulder], rs = b[.rShoulder]
        let widths = (ref + end).filter { BM.finite(ls[$0]) && BM.finite(rs[$0]) }.map { BM.norm(ls[$0] - rs[$0]) }
        let width = widths.isEmpty ? Double.nan : BM.median(widths)
        let hRef = BM.median(ref.map { BM.dot(wr[$0] - sh[$0], b.up) })
        let hEnd = BM.median(end.map { BM.dot(wr[$0] - sh[$0], b.up) })
        guard arm > 0, width > 0 else { out.flags.append("low_coverage"); return out }
        if hRef / arm < P.driftRaised { out.flags.append("arm_not_held_out") }
        let drop = hRef - hEnd
        // In shoulder widths (a frontal picture foreshortens an arm held out towards the phone).
        out.drop_pct = fin(drop / width * 100)
        if s.metric { out.drop_cm = fin(drop * 100) }
        // The turn of the palm about the forearm: the line from the little-finger knuckle to the index knuckle (3D).
        let ib = b[joint(side, .lIndexBase, .rIndexBase)], pb = b[joint(side, .lPinkyBase, .rPinkyBase)]
        func across(_ i: Int) -> (Vec3, Vec3)? {
            guard BM.finite(ib[i]), BM.finite(pb[i]), BM.finite(el[i]), BM.finite(wr[i]) else { return nil }
            let a = BM.unit(wr[i] - el[i])
            let v = ib[i] - pb[i]
            let w = v - a * BM.dot(v, a)
            guard BM.norm(w) >= 1e-9, BM.finite(a) else { return nil }
            return (a, BM.unit(w))
        }
        let refW = ref.compactMap { across($0)?.1 }
        if refW.count >= 3 {
            let w0 = BM.unit(Vec3(BM.mean(refW.map(\.x)), BM.mean(refW.map(\.y)), BM.mean(refW.map(\.z))))
            var angles: [Double] = []
            for i in end {
                guard let aw = across(i) else { continue }
                let (a, w) = aw
                var w0p = w0 - a * BM.dot(w0, a)
                guard BM.norm(w0p) >= 1e-9 else { continue }
                w0p = BM.unit(w0p)
                angles.append(atan2(BM.dot(BM.cross(w0p, w), a), BM.dot(w0p, w)) * 180 / Double.pi)
            }
            if angles.count >= 3 {
                let ang = BM.median(angles)
                // About the forearm pointing forward, the right palm turns down by a negative turn, the left by a
                // positive one: pronation is positive either side.
                out.pronation_deg = fin(side == "right" ? -ang : ang)
            }
        }
        return out
    }

    private static func fingerNose(_ b: BodyGeometry, _ side: String, _ t0: Double, _ t1: Double) -> FingerNoseSide {
        let s = b.s, times = s.times
        var out = FingerNoseSide()
        let inWindow = (0..<s.count).filter { t0 <= times[$0] && times[$0] <= t1 }
        var tip = b[joint(side, .lIndexTip, .rIndexTip)]
        var point = "index"
        if !inWindow.contains(where: { BM.finite(tip[$0]) }) { tip = b[joint(side, .lFinger, .rFinger)]; point = "middle" }
        if !inWindow.contains(where: { BM.finite(tip[$0]) }) { tip = b[joint(side, .lWrist, .rWrist)]; point = "wrist" }
        out.point = point
        let nose = b[.nose]
        // 3D: metres; 2D: shoulder widths.
        var scale = 1.0
        if !s.metric {
            let sw = inWindow.filter { BM.finite(b[.lShoulder][$0]) && BM.finite(b[.rShoulder][$0]) }
                .map { BM.norm(b[.lShoulder][$0] - b[.rShoulder][$0]) }
            scale = sw.isEmpty ? .nan : BM.median(sw)
            guard scale > 0 else { out.flags.append("low_coverage"); return out }
        }
        let d: [Double] = (0..<s.count).map { BM.finite(tip[$0]) && BM.finite(nose[$0]) ? BM.norm(tip[$0] - nose[$0]) / scale : .nan }
        let idx = inWindow
        guard idx.count >= 10 else { out.flags.append("too_short"); return out }
        let ts = idx.map { times[$0] }
        var ds = BM.fillGaps(idx.map { d[$0] }, ts, maxGap: P.cycleGapS)
        guard Double(ds.filter { !$0.isNaN }.count) >= P.cycleCoverage * Double(ds.count) else {
            out.flags.append("low_coverage")
            return out
        }
        let fps = b.fps
        ds = BM.smooth(ds, BM.oddWindow(P.noseSmoothS, fps))
        let range = BM.percentile(ds, 95) - BM.percentile(ds, 5)
        guard range > (s.metric ? 0.1 : 0.3) else {
            out.flags.append("no_movement")
            out.touches = 0
            return out
        }
        let touches = BM.localMaxima(ds.map { -$0 }, ts, minSeparation: P.noseMinSeparationS, minProminence: P.noseProminence * range)
        let outs = BM.localMaxima(ds, ts, minSeparation: P.noseMinSeparationS, minProminence: P.noseProminence * range)
        out.touches = touches.count
        if touches.count >= 2 {
            let tt = touches.map { ts[$0] }
            out.time_per_touch_s = fin(BM.median(zip(tt.dropFirst(), tt).map { $0 - $1 }))
        }
        if !touches.isEmpty {
            let closest = BM.median(touches.map { ds[$0] })
            if s.metric { out.closest_cm = fin(closest * 100) } else { out.closest_pct = fin(closest * 100) }
        }
        // Jitter: the hand's wobble around a local quadratic fit of its path in the last part of each approach.
        let half = max(2, BM.roundInt(P.noseJitterHalfS * fps))
        let dims = s.is3D ? 3 : 2
        let cols: [[Double]] = (0..<dims).map { c in BM.fillGaps(idx.map { tip[$0][c] }, ts, maxGap: P.cycleGapS) }
        let sm = cols.map { quadraticFit($0, half) }
        var res: [Double] = []
        for q in touches {
            guard let prev = outs.filter({ $0 < q }).last else { continue }
            let a = ts[prev]
            let start = ts[q] - P.noseApproachShare * (ts[q] - a)
            for i in 0..<idx.count where start <= ts[i] && ts[i] <= ts[q] {
                var r2 = 0.0
                var ok = true
                for c in 0..<dims {
                    let v = cols[c][i] - sm[c][i]
                    if v.isNaN { ok = false; break }
                    r2 += v * v
                }
                if ok { res.append(r2) }
            }
        }
        if res.count >= 5 {
            let rms = (res.reduce(0, +) / Double(res.count)).squareRoot()
            if s.metric { out.jitter_mm = fin(rms * 1000) } else { out.jitter_pct = fin(rms / scale * 100) }
        }
        return out
    }

    /// The arm-drift hold (both arms) and finger-to-nose with each arm, in the windows the app timed.
    static func armExam(_ s: BodySeries, segments: [TaskWindow]) -> ArmExamEstimate {
        let b = BodyGeometry(s)
        var out = ArmExamEstimate()
        guard !b.fps.isNaN else { out.flags.append("low_coverage"); return out }
        for seg in segments {
            let (t0, t1) = window(seg)
            if seg.task == "drift" {
                for side in ["left", "right"] { out.drift[side] = drift(b, side, t0, t1) }
            } else if seg.task == "finger_nose", let side = seg.side, side == "left" || side == "right" {
                out.finger_nose[side] = fingerNose(b, side, t0, t1)
            }
        }
        let okDrift = out.drift.values.contains { $0.drop_pct != nil }
        let okNose = out.finger_nose.values.contains { ($0.touches ?? 0) > 0 }
        out.ok = okDrift || okNose
        if segments.isEmpty { out.flags.append("no_segments") }
        return out
    }

    // MARK: hand movements (Apple Vision hand points)

    /// The signal a hand task is counted on, in every frame: finger tapping, the thumb tip to the index tip; opening and
    /// closing, the wrist to the four fingertips (both in % of the palm's length over the window); turning, the line of
    /// the knuckles (degrees, unwrapped). NaN where the points are missing.
    static func handSignal(_ h: HandSeries, _ slot: Int, _ task: String, _ t0: Double, _ t1: Double) -> [Double] {
        func pt(_ i: Int, _ j: HJ) -> Vec2? {
            let p = h.pts[i][slot][j.rawValue]
            return p.x.isNaN || p.y.isNaN ? nil : p
        }
        func dist(_ p: Vec2, _ q: Vec2) -> Double { ((p.x - q.x) * (p.x - q.x) + (p.y - q.y) * (p.y - q.y)).squareRoot() }
        var palms: [Double] = []
        for i in 0..<h.count where t0 <= h.times[i] && h.times[i] <= t1 {
            if let w = pt(i, .wrist), let m = pt(i, .middleMCP) { palms.append(dist(w, m)) }
        }
        let palm = palms.isEmpty ? Double.nan : BM.median(palms)
        var x: [Double] = []
        for i in 0..<h.count {
            var v = Double.nan
            switch task {
            case "finger_tap":
                if let a = pt(i, .thumbTip), let c = pt(i, .indexTip), palm > 0 { v = dist(a, c) / palm * 100 }
            case "open_close":
                if let w = pt(i, .wrist), palm > 0 {
                    let tips = [HJ.indexTip, .middleTip, .ringTip, .littleTip].compactMap { pt(i, $0) }
                    if tips.count == 4 { v = tips.map { dist(w, $0) }.reduce(0, +) / 4 / palm * 100 }
                }
            case "pron_sup":
                if let a = pt(i, .indexMCP), let c = pt(i, .littleMCP) { v = atan2(a.y - c.y, a.x - c.x) * 180 / Double.pi }
            default:
                break
            }
            x.append(v)
        }
        return task == "pron_sup" ? BM.unwrapDeg(x) : x
    }

    /// The least range that counts as movement in a hand task's signal.
    static func handFloor(_ task: String) -> Double { task == "pron_sup" ? P.turnFloorDeg : P.tapFloorPct }

    /// Finger tapping, opening and closing the hand, and turning it, for each hand, in the windows the app timed.
    /// Sizes: finger tapping and opening–closing in % of the palm length (wrist to middle knuckle); turning in degrees.
    static func handMoves(_ h: HandSeries, segments: [TaskWindow]) -> MovementTasksEstimate {
        var out = MovementTasksEstimate(measure: "hand_moves")
        for seg in segments {
            guard ["finger_tap", "open_close", "pron_sup"].contains(seg.task), let side = seg.side, side == "left" || side == "right" else { continue }
            let (t0, t1) = window(seg)
            let x = handSignal(h, side == "left" ? 0 : 1, seg.task, t0, t1)
            var c = cycles(h.times, x, t0, t1, floor: handFloor(seg.task))
            c.task = seg.task
            c.side = side
            c.unit = seg.task == "pron_sup" ? "deg" : "pct_palm"
            out.tasks.append(c)
        }
        out.ok = out.tasks.contains { ($0.count ?? 0) >= 2 }
        if out.tasks.isEmpty { out.flags.append("no_segments") }
        return out
    }

    // MARK: toe tapping and leg lifts (seated)

    /// The signal a foot task is counted on, in every frame, with the least range that counts as movement and the unit
    /// of its size once multiplied by 100 — or the flag that says why there is none. Toe tapping: the toe above the
    /// heel along the body's up (metres; needs the 3D track's heel and toe points). Leg lifts: the ankle's height
    /// (metres in 3D; shin lengths in 2D).
    enum FootSignal {
        case signal([Double], floor: Double, unit: String)
        case none(String)
    }

    static func footSignal(_ b: BodyGeometry, task: String, side: String, _ t0: Double, _ t1: Double) -> FootSignal {
        let s = b.s, times = s.times
        if task == "toe_tap" {
            let toe = b[joint(side, .lToe, .rToe)], heel = b[joint(side, .lHeel, .rHeel)]
            let seen = (0..<s.count).contains { t0 <= times[$0] && times[$0] <= t1 && BM.finite(toe[$0]) && BM.finite(heel[$0]) }
            guard s.metric, seen else { return .none("needs_3d") }
            return .signal((0..<s.count).map { BM.finite(toe[$0]) && BM.finite(heel[$0]) ? BM.dot(toe[$0] - heel[$0], b.up) : .nan },
                           floor: P.toeFloorM, unit: "cm")
        }
        let ank = b[joint(side, .lAnkle, .rAnkle)], knee = b[joint(side, .lKnee, .rKnee)]
        let x = (0..<s.count).map { BM.finite(ank[$0]) ? BM.dot(ank[$0], b.up) : .nan }
        if s.metric { return .signal(x, floor: P.legFloorM, unit: "cm") }
        let sh = (0..<s.count).filter { t0 <= times[$0] && times[$0] <= t1 && BM.finite(knee[$0]) && BM.finite(ank[$0]) }
            .map { BM.norm(knee[$0] - ank[$0]) }
        let shin = sh.isEmpty ? Double.nan : BM.median(sh)
        guard shin > 0 else { return .none("low_coverage") }
        return .signal(x.map { $0 / shin }, floor: P.legFloor2D, unit: "pct_shin")
    }

    /// Toe tapping (heel down, forefoot up and down) and leg lifts (the foot raised and put down), each side. Toe
    /// tapping needs the 3D track's heel and toe points; leg lifts use the ankle (2D: in shin lengths).
    static func footMoves(_ s: BodySeries, segments: [TaskWindow]) -> MovementTasksEstimate {
        let b = BodyGeometry(s)
        var out = MovementTasksEstimate(measure: "foot_moves")
        let times = s.times
        for seg in segments {
            guard ["toe_tap", "leg_agility"].contains(seg.task), let side = seg.side, side == "left" || side == "right" else { continue }
            let (t0, t1) = window(seg)
            var c = CycleStats()
            switch footSignal(b, task: seg.task, side: side, t0, t1) {
            case .signal(let x, let floor, let unit):
                c = scaled(cycles(times, x, t0, t1, floor: floor), 100)
                c.unit = unit
            case .none(let flag):
                c.flags.append(flag)
            }
            c.task = seg.task
            c.side = side
            out.tasks.append(c)
        }
        out.ok = out.tasks.contains { ($0.count ?? 0) >= 2 }
        if out.tasks.isEmpty { out.flags.append("no_segments") }
        return out
    }

    // MARK: heel-to-toe walking

    /// Unit horizontal direction of the pelvis from t0 to t1 (nil if it moved under 0.3 leg lengths).
    private static func walkDirection(_ b: BodyGeometry, _ t0: Double, _ t1: Double) -> (Double, Double)? {
        let times = b.s.times
        let sel = (0..<b.s.count).filter { t0 <= times[$0] && times[$0] <= t1 && BM.finite(b.hip[$0]) }
        guard sel.count >= 6 else { return nil }
        let n = max(3, sel.count / 10)
        let a = sel.prefix(n).map { b.horizontal(b.hip[$0]) }
        let c = sel.suffix(n).map { b.horizontal(b.hip[$0]) }
        let d = (BM.median(c.map { $0.0 }) - BM.median(a.map { $0.0 }), BM.median(c.map { $0.1 }) - BM.median(a.map { $0.1 }))
        let dn = (d.0 * d.0 + d.1 * d.1).squareRoot()
        guard dn > 0.3 * b.legLength else { return nil }
        return (d.0 / dn, d.1 / dn)
    }

    /// Ten heel-to-toe steps (3D): for each landing, the gap from the front heel to the back toe along the walk and
    /// how far to the side of the line walked the foot landed. `close_steps`: landings within the video's tolerance.
    static func tandemWalk(_ s: BodySeries, cue: Double?, end: Double?) -> TandemEstimate {
        let b = BodyGeometry(s)
        var out = TandemEstimate()
        let times = s.times
        guard b.legLength > 0, !b.fps.isNaN, let firstT = times.first, let lastT = times.last else {
            out.flags.append("low_coverage")
            return out
        }
        let t0 = cue ?? firstT, t1 = end ?? lastT
        guard s.is3D else {
            // From the front, a 2D picture hardly shows the feet moving along the walk.
            out.flags.append("needs_3d")
            return out
        }
        let lands = Array(VideoMeasures.footMovements(b, t0, t1, swing: P.tandemSwingSpeed).filter { $0.land >= t0 }.prefix(P.tandemMaxSteps))
        out.steps = lands.count
        if lands.count >= 2 { out.time_s = lands[lands.count - 1].land - t0 }
        guard let u = walkDirection(b, t0, t1) else { out.flags.append("walked_too_little"); return out }
        let w = (-u.1, u.0)
        var hz: [AJ: ([Double], [Double])] = [:]
        for j in [AJ.lAnkle, .lHeel, .lToe, .rAnkle, .rHeel, .rToe] {
            let pts = b[j].map { BM.finite($0) ? b.horizontal($0) : (Double.nan, Double.nan) }
            hz[j] = (pts.map { $0.0 }, pts.map { $0.1 })
        }
        func at(_ j: AJ, _ t: Double) -> (Double, Double) {
            (BM.valueAt(times, hz[j]!.0, t), BM.valueAt(times, hz[j]!.1, t))
        }
        var gaps: [Double] = [], lats: [Double] = []
        for m in lands {
            // The foot that landed: the one that moved more between lift and landing.
            let a0 = at(.lAnkle, m.lift), a1 = at(.lAnkle, m.land), c0 = at(.rAnkle, m.lift), c1 = at(.rAnkle, m.land)
            let movedL = ((a1.0 - a0.0) * (a1.0 - a0.0) + (a1.1 - a0.1) * (a1.1 - a0.1)).squareRoot()
            let movedR = ((c1.0 - c0.0) * (c1.0 - c0.0) + (c1.1 - c0.1) * (c1.1 - c0.1)).squareRoot()
            guard !movedL.isNaN, !movedR.isNaN else { continue }
            let left = movedL >= movedR
            let t = m.land + 0.1
            let heel = at(left ? .lHeel : .rHeel, t), toe = at(left ? .rToe : .lToe, t), af = at(left ? .lAnkle : .rAnkle, t)
            guard ![heel.0, heel.1, toe.0, toe.1, af.0, af.1].contains(where: \.isNaN) else { continue }
            gaps.append((heel.0 - toe.0) * u.0 + (heel.1 - toe.1) * u.1)
            lats.append(af.0 * w.0 + af.1 * w.1)
        }
        if !gaps.isEmpty {
            // Sideways from the line walked: the landings' median position across the walk.
            let line = BM.median(lats)
            let side = lats.map { $0 - line }
            out.gap_cm = fin(BM.median(gaps) * 100)
            out.largest_gap_cm = gaps.max().map { $0 * 100 }
            out.sideways_cm = fin(BM.median(side.map { abs($0) }) * 100)
            out.side_steps = side.filter { abs($0) > P.tandemSideStepM }.count
            out.close_steps = zip(gaps, side).filter { $0.0 <= P.tandemGapM && abs($0.1) <= P.tandemLateralM }.count
            out.ok = true
        } else {
            out.flags.append("steps_not_found")
        }
        return out
    }

    // MARK: walking on the toes and on the heels

    /// Toe walking: how high each heel stays above its toe while the foot is on the floor; heel walking: how high
    /// each forefoot stays above its heel. Relative to the foot standing flat before the first task when the video
    /// shows that (3D only).
    static func heelToeWalk(_ s: BodySeries, segments: [TaskWindow]) -> HeelToeEstimate {
        let b = BodyGeometry(s)
        var out = HeelToeEstimate()
        let times = s.times
        guard s.is3D, b[.lHeel].contains(where: BM.finite) else { out.flags.append("needs_3d"); return out }
        guard b.legLength > 0, !b.fps.isNaN else { out.flags.append("low_coverage"); return out }
        let first = segments.map(\.start).min()
        let win = BM.oddWindow(MeasureParams.footSmoothS, b.fps)
        func lift(_ left: Bool, _ i: Int, _ toes: Bool) -> Double {
            let heel = b[left ? .lHeel : .rHeel][i], toe = b[left ? .lToe : .rToe][i]
            guard BM.finite(heel), BM.finite(toe) else { return .nan }
            return toes ? BM.dot(heel - toe, b.up) : BM.dot(toe - heel, b.up)
        }
        func speeds(_ left: Bool) -> [Double] {
            let xy = b[left ? .lAnkle : .rAnkle].map { BM.finite($0) ? b.horizontal($0) : (Double.nan, Double.nan) }
            let xs = BM.smooth(xy.map { $0.0 }, win), ys = BM.smooth(xy.map { $0.1 }, win)
            var sp = [Double](repeating: .nan, count: s.count)
            if s.count > 4 {
                for i in 2..<(s.count - 2) {
                    let a = i - 2, c = i + 2
                    if !xs[a].isNaN && !xs[c].isNaN && !ys[a].isNaN && !ys[c].isNaN && times[c] > times[a] {
                        sp[i] = ((xs[c] - xs[a]) * (xs[c] - xs[a]) + (ys[c] - ys[a]) * (ys[c] - ys[a])).squareRoot()
                            / (times[c] - times[a]) / b.legLength
                    }
                }
            }
            return sp
        }
        let sp = [true: speeds(true), false: speeds(false)]
        for seg in segments where seg.task == "toe_walk" || seg.task == "heel_walk" {
            let (t0, t1) = window(seg)
            let toes = seg.task == "toe_walk"
            var res = HeelToeTask(task: seg.task)
            res.steps = VideoMeasures.footMovements(b, t0, t1).filter { t0 <= $0.land && $0.land <= t1 }.count
            for (side, left) in [("left", true), ("right", false)] {
                let still = sp[left]!
                let vals = (0..<s.count).filter { t0 <= times[$0] && times[$0] <= t1 && !still[$0].isNaN && still[$0] < P.heelToeStillSpeed }
                    .map { lift(left, $0, toes) }.filter { !$0.isNaN }
                guard vals.count >= 5 else { res.flags.append(side + "_not_seen"); continue }
                var v = BM.median(vals)
                if let first {
                    let flat = (0..<s.count).filter { times[$0] < first }.map { lift(left, $0, toes) }.filter { !$0.isNaN }
                    if flat.count >= 5 {
                        v -= BM.median(flat)
                    } else if !res.flags.contains("no_flat_reference") {
                        res.flags.append("no_flat_reference")
                    }
                }
                if side == "left" { res.left_cm = fin(v * 100) } else { res.right_cm = fin(v * 100) }
            }
            out.tasks.append(res)
        }
        out.ok = out.tasks.contains { $0.left_cm != nil || $0.right_cm != nil }
        if out.tasks.isEmpty { out.flags.append("no_segments") }
        return out
    }
}
