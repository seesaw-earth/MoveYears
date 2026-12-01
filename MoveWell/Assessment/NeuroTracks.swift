// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// A neurological test's video over time, part by part: what the review draws under the video — the video's time
// labelled with what the app said and timed (the instruction, the part between Go and Stop), and a curve of each part's
// own signal (finger-to-nose: the fingertip's distance from the nose and the elbow's angle; arms held out: each wrist's
// height; the repeated movements of a hand or a foot — finger tapping, opening and closing, turning the hand, toe
// tapping, leg lifts: the very signal the count reads, with a mark at every movement counted) — and a few measures the Python reference does not have yet: the elbow's range in finger-to-nose (how far it
// bends and straightens: with the time and the accuracy, what kinematic studies of the test report — Rodrigues 2017,
// Johansson 2017, J Neuroeng Rehabil), the rhythm of the touches, and how much of the part was seen.
//
// Swift only (no reference implementation, no parity fixture): checked on synthetic figures in
// Checks/linux/check_review_main.swift. Descriptive, like the measures themselves: nothing here grades a movement.
// Foundation only.

import Foundation

/// Something the app said while a test was recorded, by its time in the video (seconds): "say" (a part's instruction
/// begins), "go" (the start cue of a part) or "stop" (the part's end, where "Stop" is said). The recording has no
/// sound: these are the times the app spoke, not something heard.
struct CheckCue: Codable, Hashable, Sendable {
    var t: Double
    var kind: String
    /// The part of the test's script it belongs to (from 0).
    var part: Int
}

/// A stretch of a test video's time and what it is.
struct CheckTimeLabel: Equatable, Hashable, Sendable {
    enum Kind: Equatable, Hashable, Sendable {
        /// The app is saying what to do next (known only for recordings that kept their cues).
        case instruction
        /// A part of the test, from its start cue to its end.
        case part
        /// Anything else: before the first instruction, between parts, after the last.
        case between
    }
    var kind: Kind
    /// The window it belongs to (the place in `segments`); -1 for `.between`.
    var index: Int
    var task: String
    var side: String?
    var start: Double
    var end: Double
}

/// One line of a part's curve.
struct NeuroLine: Equatable, Sendable {
    /// "nose_distance", "elbow", "wrist_left", "wrist_right"; the repeated movements: "finger_gap", "hand_opening",
    /// "hand_turn", "toe_height", "foot_height", "foot_height_shin".
    var key: String
    /// "cm", "deg", or a percentage: "pct" (of a shoulder width), "pct_palm" (of the palm's length), "pct_shin".
    var unit: String
    var values: [Double]
}

/// A part's signals over its own time.
struct NeuroPartTrack: Equatable, Sendable {
    var index: Int
    var task: String
    var side: String?
    var start: Double
    var end: Double
    var times: [Double]
    var lines: [NeuroLine]
    /// Moments worth a mark on the part's first line: finger-to-nose, each touch; a repeated movement, each one counted.
    var marks: [Double]
    /// The share of the part's frames in which its points were tracked (0 … 1).
    var seen: Double
}

/// An arm's finger-to-nose beyond the reference's numbers.
struct ArmMovementExtra: Codable, Hashable, Sendable {
    /// The elbow's angle (shoulder–elbow–wrist; 180 = straight) at its most bent and its straightest: the 2nd and
    /// 98th percentile over the part (3D tracks only: a 2D angle depends on where the camera stood).
    var elbow_min_deg: Double?
    var elbow_max_deg: Double?
    /// The variation of the time between touches (standard deviation / mean; three intervals or more).
    var interval_cv: Double?
    /// The share of the part in which the fingertip (or the wrist) and the nose were tracked.
    var seen: Double?

    var elbowRange: Double? {
        guard let lo = elbow_min_deg, let hi = elbow_max_deg else { return nil }
        return hi - lo
    }
}

struct NeuroExtras: Codable, Hashable, Sendable {
    static let currentVersion = 1
    var version = NeuroExtras.currentVersion
    var finger_nose: [String: ArmMovementExtra] = [:]
}

enum NeuroTracks {
    typealias P = NeuroParams

    // MARK: the video's time, labelled

    /// The whole of a video's time as labels in order, from the windows the app timed and (when the recording kept
    /// them) the moments it began each instruction.
    static func labels(segments: [TaskWindow], cues: [CheckCue]?, duration: Double) -> [CheckTimeLabel] {
        let d = max(0, duration)
        var out: [CheckTimeLabel] = []
        var cursor = 0.0
        let ordered = segments.enumerated().sorted { $0.element.start < $1.element.start }
        let says = (cues ?? []).filter { $0.kind == "say" && $0.t.isFinite }.map(\.t).sorted()
        for (index, w) in ordered {
            let start = min(max(w.start, cursor), d), end = min(max(w.start + w.planned, start), d)
            guard end > start else { continue }
            // The instruction for this part: the last one begun after the part before it ended.
            let say = says.last { $0 >= cursor - 0.05 && $0 < start - 0.05 }.map { max($0, cursor) }
            let lead = say ?? start
            if lead - cursor > 0.05 {
                out.append(CheckTimeLabel(kind: .between, index: -1, task: "", side: nil, start: cursor, end: lead))
            }
            if let say, start - say > 0.05 {
                out.append(CheckTimeLabel(kind: .instruction, index: index, task: w.task, side: w.side, start: say, end: start))
            }
            out.append(CheckTimeLabel(kind: .part, index: index, task: w.task, side: w.side, start: start, end: end))
            cursor = end
        }
        if d - cursor > 0.05 || out.isEmpty {
            out.append(CheckTimeLabel(kind: .between, index: -1, task: "", side: nil, start: cursor, end: max(d, cursor)))
        }
        return out
    }

    // MARK: signals

    private static func joint(_ side: String, _ l: AJ, _ r: AJ) -> AJ { side == "left" ? l : r }

    /// The elbow's angle in every frame (shoulder–elbow–wrist; 180 = straight; NaN where a point is missing).
    static func elbowAngle(_ b: BodyGeometry, side: String) -> [Double] {
        let sh = b[joint(side, .lShoulder, .rShoulder)], el = b[joint(side, .lElbow, .rElbow)], wr = b[joint(side, .lWrist, .rWrist)]
        return (0..<b.s.count).map { i in
            guard BM.finite(sh[i]), BM.finite(el[i]), BM.finite(wr[i]) else { return .nan }
            let a = sh[i] - el[i], c = wr[i] - el[i]
            guard BM.norm(a) > 1e-9, BM.norm(c) > 1e-9 else { return .nan }
            return BM.angleDeg(a, c)
        }
    }

    /// The fingertip's distance from the nose over a part, as the measure reads it (the index fingertip, else the
    /// middle one, else the wrist; metres in 3D, shoulder widths in 2D), smoothed the same way: with the touches.
    private struct NoseSignal {
        var idx: [Int]
        var ts: [Double]
        var d: [Double]
        var touches: [Int]
        var seen: Double
        var scale: Double
    }

    private static func noseSignal(_ b: BodyGeometry, _ side: String, _ t0: Double, _ t1: Double) -> NoseSignal? {
        let s = b.s, times = s.times
        let idx = (0..<s.count).filter { t0 <= times[$0] && times[$0] <= t1 }
        guard idx.count >= 10, !b.fps.isNaN else { return nil }
        var tip = b[joint(side, .lIndexTip, .rIndexTip)]
        if !idx.contains(where: { BM.finite(tip[$0]) }) { tip = b[joint(side, .lFinger, .rFinger)] }
        if !idx.contains(where: { BM.finite(tip[$0]) }) { tip = b[joint(side, .lWrist, .rWrist)] }
        let nose = b[.nose]
        var scale = 1.0
        if !s.metric {
            let sw = idx.filter { BM.finite(b[.lShoulder][$0]) && BM.finite(b[.rShoulder][$0]) }
                .map { BM.norm(b[.lShoulder][$0] - b[.rShoulder][$0]) }
            scale = sw.isEmpty ? .nan : BM.median(sw)
            guard scale > 0 else { return nil }
        }
        let ts = idx.map { times[$0] }
        let raw = idx.map { BM.finite(tip[$0]) && BM.finite(nose[$0]) ? BM.norm(tip[$0] - nose[$0]) / scale : Double.nan }
        let seen = Double(raw.filter { !$0.isNaN }.count) / Double(raw.count)
        var ds = BM.fillGaps(raw, ts, maxGap: P.cycleGapS)
        ds = BM.smooth(ds, BM.oddWindow(P.noseSmoothS, b.fps))
        var touches: [Int] = []
        if Double(ds.filter { !$0.isNaN }.count) >= P.cycleCoverage * Double(ds.count) {
            let range = BM.percentile(ds, 95) - BM.percentile(ds, 5)
            if range > (s.metric ? 0.1 : 0.3) {
                touches = BM.localMaxima(ds.map { -$0 }, ts, minSeparation: P.noseMinSeparationS, minProminence: P.noseProminence * range)
            }
        }
        return NoseSignal(idx: idx, ts: ts, d: ds, touches: touches, seen: seen, scale: scale)
    }

    // MARK: curves

    /// The curves, from the body's track, of an arm examination's parts (arms held out; finger to nose with each arm)
    /// and of the foot movements (toe tapping, leg lifts), in the windows the app timed. The hand movements are read
    /// from the hand points (`tracks(hands:segments:)`); tremor and the walks have labels and numbers but no curve.
    static func tracks(_ s: BodySeries, segments: [TaskWindow]) -> [NeuroPartTrack] {
        let b = BodyGeometry(s)
        guard !b.fps.isNaN else { return [] }
        var out: [NeuroPartTrack] = []
        for (index, w) in segments.enumerated() {
            let t0 = w.start, t1 = w.start + w.planned
            if w.task == "finger_nose", let side = w.side, side == "left" || side == "right" {
                guard let n = noseSignal(b, side, t0, t1) else { continue }
                let all = elbowAngle(b, side: side)
                let elbow = BM.smooth(BM.fillGaps(n.idx.map { all[$0] }, n.ts, maxGap: P.cycleGapS), BM.oddWindow(P.noseSmoothS, b.fps))
                // Centimetres in 3D; hundredths of a shoulder width in 2D.
                out.append(NeuroPartTrack(index: index, task: w.task, side: side, start: t0, end: t1, times: n.ts,
                                          lines: [NeuroLine(key: "nose_distance", unit: s.metric ? "cm" : "pct", values: n.d.map { $0 * 100 }),
                                                  NeuroLine(key: "elbow", unit: "deg", values: elbow)],
                                          marks: n.touches.map { n.ts[$0] }, seen: n.seen))
            } else if w.task == "drift" {
                let idx = (0..<s.count).filter { t0 <= s.times[$0] && s.times[$0] <= t1 }
                guard idx.count >= 10 else { continue }
                let ts = idx.map { s.times[$0] }
                let ls = b[.lShoulder], rs = b[.rShoulder]
                let widths = idx.filter { BM.finite(ls[$0]) && BM.finite(rs[$0]) }.map { BM.norm(ls[$0] - rs[$0]) }
                let width = widths.isEmpty ? Double.nan : BM.median(widths)
                var lines: [NeuroLine] = []
                var seen = 0.0
                for side in ["left", "right"] {
                    let sh = b[joint(side, .lShoulder, .rShoulder)], wr = b[joint(side, .lWrist, .rWrist)]
                    let raw = idx.map { BM.finite(sh[$0]) && BM.finite(wr[$0]) ? BM.dot(wr[$0] - sh[$0], b.up) : Double.nan }
                    seen += Double(raw.filter { !$0.isNaN }.count) / Double(raw.count) / 2
                    // Against where the arm was in the measure's own reference stretch (1 to 3 s into the hold).
                    let ref = zip(ts, raw).filter { t0 + P.driftRef.0 <= $0.0 && $0.0 <= t0 + P.driftRef.1 && !$0.1.isNaN }.map(\.1)
                    let base = ref.count >= 3 ? BM.median(ref) : BM.median(raw.filter { !$0.isNaN })
                    let scale = s.metric ? 100.0 : (width > 0 ? 100.0 / width : Double.nan)
                    let h = BM.smooth(BM.fillGaps(raw, ts, maxGap: P.cycleGapS), BM.oddWindow(0.3, b.fps)).map { ($0 - base) * scale }
                    lines.append(NeuroLine(key: "wrist_" + side, unit: s.metric ? "cm" : "pct", values: h))
                }
                out.append(NeuroPartTrack(index: index, task: w.task, side: w.side, start: t0, end: t1, times: ts, lines: lines, marks: [], seen: seen))
            } else if w.task == "toe_tap" || w.task == "leg_agility", let side = w.side, side == "left" || side == "right" {
                // What the count reads (NeuroMeasures.footMoves), in its unit: centimetres, or hundredths of a shin.
                guard case .signal(let x, let floor, let unit) = NeuroMeasures.footSignal(b, task: w.task, side: side, t0, t1) else { continue }
                let key = w.task == "toe_tap" ? "toe_height" : (unit == "cm" ? "foot_height" : "foot_height_shin")
                // The toes are read against the heel; a lifted foot against where it rests (the part's low values).
                if let part = repeated(index: index, task: w.task, side: side, t0, t1, times: s.times, x: x, floor: floor,
                                       key: key, unit: unit, scale: 100, zero: w.task == "toe_tap" ? .asRead : .low) {
                    out.append(part)
                }
            }
        }
        return out
    }

    /// The curves of the hand-movement test's parts (finger tapping, opening and closing, turning the hand), from the
    /// hand points, in the windows the app timed: what the count reads (NeuroMeasures.handMoves).
    static func tracks(hands h: HandSeries, segments: [TaskWindow]) -> [NeuroPartTrack] {
        var out: [NeuroPartTrack] = []
        for (index, w) in segments.enumerated() {
            guard let side = w.side, side == "left" || side == "right" else { continue }
            let key: String
            switch w.task {
            case "finger_tap": key = "finger_gap"
            case "open_close": key = "hand_opening"
            case "pron_sup": key = "hand_turn"
            default: continue
            }
            let t0 = w.start, t1 = w.start + w.planned
            let x = NeuroMeasures.handSignal(h, side == "left" ? 0 : 1, w.task, t0, t1)
            // Finger gap and opening in % of the palm's length; the turn in degrees around its middle (the angle's
            // zero is where the camera's horizontal happens to be).
            let turn = w.task == "pron_sup"
            if let part = repeated(index: index, task: w.task, side: side, t0, t1, times: h.times, x: x, floor: NeuroMeasures.handFloor(w.task),
                                   key: key, unit: turn ? "deg" : "pct_palm", scale: 1, zero: turn ? .middle : .asRead) {
                out.append(part)
            }
        }
        return out
    }

    /// Where a repeated movement's curve has its zero.
    private enum Zero {
        /// As the count reads it (a distance: zero is touching).
        case asRead
        /// The middle of the part (an angle with no meaningful zero).
        case middle
        /// The part's low values (a height: zero is at rest).
        case low
    }

    /// A repeated movement's part as a curve: the signal exactly as the count read it (NeuroMeasures.cycleTrace: gaps
    /// filled, smoothed), in the unit of its size, with a mark at every movement counted — so the dots on the curve
    /// are the number in the result. Nil when the part is too short or nothing of it was tracked.
    private static func repeated(index: Int, task: String, side: String, _ t0: Double, _ t1: Double, times: [Double], x: [Double],
                                 floor: Double, key: String, unit: String, scale: Double, zero: Zero) -> NeuroPartTrack? {
        let trace = NeuroMeasures.cycleTrace(times, x, t0, t1, floor: floor)
        let have = trace.values.filter { $0.isFinite }
        guard trace.times.count >= 10, !have.isEmpty else { return nil }
        let raw = times.indices.filter { t0 <= times[$0] && times[$0] <= t1 }.map { x[$0] }
        let seen = raw.isEmpty ? 0 : Double(raw.filter { !$0.isNaN }.count) / Double(raw.count)
        let base: Double
        switch zero {
        case .asRead: base = 0
        case .middle: base = BM.median(have)
        case .low: base = BM.percentile(have, 5)
        }
        return NeuroPartTrack(index: index, task: task, side: side, start: t0, end: t1, times: trace.times,
                              lines: [NeuroLine(key: key, unit: unit, values: trace.values.map { ($0 - base) * scale })],
                              marks: trace.peaks, seen: seen)
    }

    // MARK: measures beyond the reference

    /// The elbow's range, the touches' rhythm and what was seen, for each arm's finger-to-nose (nil: no such part).
    static func extras(_ s: BodySeries, segments: [TaskWindow]) -> NeuroExtras? {
        let b = BodyGeometry(s)
        guard !b.fps.isNaN else { return nil }
        var out = NeuroExtras()
        for w in segments where w.task == "finger_nose" {
            guard let side = w.side, side == "left" || side == "right", let n = noseSignal(b, side, w.start, w.start + w.planned) else { continue }
            var e = ArmMovementExtra()
            e.seen = (n.seen * 100).rounded() / 100
            if n.touches.count >= 4 {
                let tt = n.touches.map { n.ts[$0] }
                let iv = zip(tt.dropFirst(), tt).map { $0 - $1 }
                let m = BM.mean(iv)
                if m > 0 { e.interval_cv = finite(BM.std(iv) / m) }
            }
            if s.is3D {
                let all = elbowAngle(b, side: side)
                let a = BM.smooth(BM.fillGaps(n.idx.map { all[$0] }, n.ts, maxGap: P.cycleGapS), BM.oddWindow(P.noseSmoothS, b.fps)).filter { !$0.isNaN }
                if Double(a.count) >= P.cycleCoverage * Double(n.idx.count) {
                    e.elbow_min_deg = finite(BM.percentile(a, 2))
                    e.elbow_max_deg = finite(BM.percentile(a, 98))
                }
            }
            out.finger_nose[side] = e
        }
        return out.finger_nose.isEmpty ? nil : out
    }

    private static func finite(_ x: Double) -> Double? { x.isFinite ? x : nil }
}
