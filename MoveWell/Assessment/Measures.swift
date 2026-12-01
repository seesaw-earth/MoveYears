// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Video estimates for the standard tests — EXPERIMENTAL, not validated on real recordings. Mirrors
// Research/elder-assessment/elder/measures.py; Tests/AssessmentKitTests checks the two agree number for number.
//
// Every threshold in MeasureParams is an engineering prior chosen by MoveWell, not a clinical cut-off. The app
// shows these numbers as "video estimate (experimental)" beside the value measured the standard way and the
// public build never scores them (App/DisplayPolicy.swift).
//
//   chairStands – five chair stands (time to the fifth full stand) and 30 s chair stands (count)
//   tug         – Timed Up and Go: total time, rise / walk out / turn / return-and-sit, steps
//   balance     – hold time and sway for each stance window the app timed
//   walk        – 4 m usual-pace walk: leading heel past 4 m, speed, cadence, arm swing
//   tremor      – dominant frequency of rhythmic wrist movement (3–12 Hz) relative to the elbow
//   armCurl     – 30 s arm curl (Senior Fitness Test): full curls of the elbow in 30 s
//   stepInPlace – 2 min step (Senior Fitness Test): right-knee lifts to the target height in 2 min
//   sitReach    – chair sit-and-reach (Senior Fitness Test): middle fingertips past (+) or short of (−) the toe
//   The TUG also counts the steps of its turn, and the chair stands report how fast the hips rise.
//
// Senior Fitness Test procedures: Rikli & Jones (1999, 2013), as reproduced in the PhenX Toolkit (protocol
// 150202): a curl counts through the full range, back to straight in between, and an arm more than halfway up at
// the end of the 30 s counts; the step test counts the right knee reaching the target; the reach is held 2 s with
// the extended knee straight, and the better of two trials is kept.
// Foundation only.

import Foundation

enum MeasureParams {
    static let standRatio = 0.85
    static let sitRatio = 0.70
    static let smoothS = 0.20
    static let plateau = 0.05
    static let minCoverage = 0.70
    static let handsOffChest = 0.50
    static let turnStartDeg = 30.0
    static let turnEndDeg = 150.0
    static let stepMinSeparationS = 0.25
    static let stepMinProminence = 0.08
    static let footMoved = 0.12
    static let footDown = 0.03
    static let holdPersistS = 0.20
    static let swaySmoothS = 0.33
    static let noseToHeelOverHeight = 0.88
    static let noseToAnkleOverHeight = 0.86
    static let ankleAheadOfHeelM = 0.05
    static let toeAheadOfAnkleM = 0.15
    static let walkOnsetM = 0.05
    static let tremorBand = (3.0, 12.0)
    static let tremorMinFPS = 20.0
    static let tremorMinSeconds = 6.0
    static let tremorSegmentS = 2.0
    static let tremorProminence = 5.0
    // 30 s arm curl: the elbow angle between upper arm and forearm (180° = straight).
    static let curlFlexedDeg = 75.0          // at or below: the forearm is fully up (the curl counts here)
    static let curlExtendedDeg = 135.0       // at or above: the arm is back down, straight
    static let curlSmoothS = 0.10
    static let curlUpperArmDeg = 25.0        // upper arm swinging more than this within a curl (SFT holds it still)
    // 2 min step: the knee's rise in thigh lengths, 1 + (knee − hip)·up / thigh (0 hanging, 1 thigh level). The
    // target, midway between kneecap and iliac crest, is about 0.55 thigh lengths of joint-centre rise (derivation
    // in measures.py; an assumption to validate against the tape-measured target).
    static let stepTargetRise = 0.55
    static let stepLiftRise = 0.30           // a knee lift starts
    static let stepResetRise = 0.15          // the knee is down again
    static let stepSmoothS = 0.10
    static let stepShortShare = 0.25         // flag when more than this share of right-knee lifts stay below target
    // Chair sit-and-reach.
    static let reachSmoothS = 0.30
    static let reachHoldS = 2.0              // SFT: the reach is held 2 s
    static let reachKneeStraightDeg = 160.0
    static let reachMinSeparationS = 4.0
    static let reachMinProminenceM = 0.05
    static let reachNotHeldM = 0.03          // a momentary reach this much beyond the held one
    static let reachHandsUnevenM = 0.05
    // Steps of the TUG turn.
    static let footSmoothS = 0.15
    static let footSwingSpeed = 0.40         // leg lengths per second: the foot is moving (a movement must reach this) …
    static let footStillSpeed = 0.15         // … and lasts until the foot slows below this, i.e. has nearly landed
    static let footMinMove = 0.06            // leg lengths: a shorter movement is not a step
    static let turnStepsFromDeg = 10.0       // the turn's steps follow the last landing within this of the walk-out …
    static let turnStepsToDeg = 170.0        // … heading, up to and including the first landing this far round
    // Turn on the spot (TURN 180).
    static let turnFoundDeg = 150.0          // the heading has come this far round from where it stood: a turn
    static let turnRestS = 1.0               // no foot movement for this long after it: the turn is over
    static let turnRefS = 0.5                // the standing heading: the median over this long before the search starts
    static let turnSwingSpeed = 0.25         // leg lengths per second: a turn's steps are slower than walking ones
    // Back scratch.
    static let scratchElbowUp = 0.10         // × leg length: the over-the-shoulder elbow this far above its shoulder …
    static let scratchBehindM = 0.02         // … and both middle fingertips this far behind the neck: in position
    static let scratchMinS = 1.0             // an attempt: in position for at least this long (gaps up to 0.3 s bridged)
    static let scratchHoldS = 0.5            // its score: the best median over a window this long
    static let scratchSmoothS = 0.20
    static let scratchSidewaysM = 0.05       // fingertips farther apart than this across the back (the helper aligns them)
    static let version = "v1"
}

// MARK: - results (JSON keys = the Python reference's)

struct ChairStandEstimate: Codable, Hashable, Sendable {
    var measure: String
    var ok = false
    var flags: [String] = []
    var params = MeasureParams.version
    var start_method: String?
    var full_stands: [Double]?
    var seat_offs: [Double]?
    var max_trunk_flexion_deg: Double?
    var median_rise_s: Double?
    var rise_times_s: [Double]?
    /// How far and how fast the hips rise from seat-off to full stand (3D only; model metres, descriptive — the
    /// muscle-power equation uses the standard test time).
    var rise_height_m: Double?
    var rise_velocity_mps: Double?
    var count: Int?
    var time_s: Double?
}

struct TUGEstimate: Codable, Hashable, Sendable {
    var measure = "tug"
    var ok = false
    var flags: [String] = []
    var params = MeasureParams.version
    var start_method: String?
    var time_s: Double?
    var seat_off_s: Double?
    var stand_s: Double?
    var seated_s: Double?
    var rise_s: Double?
    var sit_down_s: Double?
    var walk_out_s: Double?
    var turn_s: Double?
    var return_and_sit_s: Double?
    /// Steps of the turn and their landing times (3D only; descriptive — no published cut-off).
    var turn_steps: Int?
    var turn_step_times: [Double]?
    var steps: Int?
    var cadence_spm: Double?
    /// Arm swing on the way out and back (3D, cm): in a side view each arm is nearer the phone one way, so the two
    /// nearer arms give the asymmetry (Zifchock's symmetry angle, %). Descriptive; compared only with the person's
    /// own earlier videos.
    var arm_swing_out_cm: ArmSwing?
    var arm_swing_back_cm: ArmSwing?
    var arm_swing_near_cm: ArmSwing?
    var arm_swing_asymmetry_pct: Double?
}

struct BalanceWindow: Codable, Hashable, Sendable {
    /// side_by_side | semi_tandem | tandem | single_leg_left | single_leg_right (named by the standing leg;
    /// single_leg, either foot, in older records)
    var stance: String
    var start: Double
    var planned: Double = 10
}

struct BalanceEstimate: Codable, Hashable, Sendable {
    var stance: String
    var start: Double
    var planned: Double
    var flags: [String] = []
    var hold_s: Double?
    var held_full: Bool?
    var sway_rms: Double?
    var sway_unit: String?
    /// One-leg stances: the foot seen lifted ("left" / "right"); other_foot_lifted when not the one asked for.
    var lifted: String?
}

struct ArmSwing: Codable, Hashable, Sendable {
    var left: Double
    var right: Double
}

struct WalkEstimate: Codable, Hashable, Sendable {
    var measure = "walk"
    var ok = false
    var flags: [String] = []
    var params = MeasureParams.version
    var scale_method: String?
    var start_method: String?
    var time_s: Double?
    var speed_mps: Double?
    var steady_speed_mps: Double?
    var steps: Int?
    var cadence_spm: Double?
    var step_time_cv: Double?
    var arm_swing_cm: ArmSwing?
    var arm_swing_difference: Double?
    /// Zifchock's symmetry angle (%): 0 when both arms swing alike, 50 when one does not swing.
    var arm_swing_asymmetry_pct: Double?
    /// The arm nearer the phone ("left" / "right"): the other one is partly hidden in a side view.
    var near_arm: String?
}

struct TremorSide: Codable, Hashable, Sendable {
    var frequency_hz: Double?
    var prominence: Double?
    var rhythmic: Bool?
    var rms: Double?
    var rms_unit: String?
    var flags: [String] = []
}

struct TremorEstimate: Codable, Hashable, Sendable {
    var measure = "tremor"
    var flags: [String] = []
    var params = MeasureParams.version
    var sides: [String: TremorSide] = [:]
}

struct ArmCurlEstimate: Codable, Hashable, Sendable {
    var measure = "arm_curl"
    var ok = false
    var flags: [String] = []
    var params = MeasureParams.version
    /// "given" (the arm with the weight was known) or "range" (the arm whose elbow moved more).
    var side_method: String?
    var side: String?
    var start_method: String?
    var curl_times: [Double]?
    var count: Int?
    var top_angle_deg: Double?
    var bottom_angle_deg: Double?
    var upper_arm_swing_deg: Double?
}

struct StepTestEstimate: Codable, Hashable, Sendable {
    var measure = "step_in_place"
    var ok = false
    var flags: [String] = []
    var params = MeasureParams.version
    var target_rise = MeasureParams.stepTargetRise
    /// "standing" (from standing still before the first lift), "body" (the whole recording) or "camera" (2D).
    var up_method: String?
    var start_method: String?
    /// The score: right-knee lifts that reached the target.
    var count: Int?
    var left_count: Int?
    var right_lifts: Int?
    var left_lifts: Int?
    var right_short: Int?
    var left_short: Int?
    var right_median_peak_rise: Double?
    var left_median_peak_rise: Double?
    var lifts_per_min: Double?
    var longest_pause_s: Double?
}

struct SitReachTrial: Codable, Hashable, Sendable {
    var time: Double
    var flags: [String] = []
    var reach_cm: Double?
    var peak_reach_cm: Double?
}

struct SitReachEstimate: Codable, Hashable, Sendable {
    var measure = "sit_reach"
    var ok = false
    var flags: [String] = []
    var params = MeasureParams.version
    var trials: [SitReachTrial] = []
    /// "given" or "knee" (the straighter leg is the extended one).
    var side_method: String?
    var side: String?
    /// The better held reach of the last two trials (earlier ones are the practice): + past the toe, − short of it.
    var reach_cm: Double?
    /// "leg": measured along the extended leg (hip → ankle), as a ruler laid along the shin.
    var along: String?
    var scale_method: String?
}

struct TurnEstimate: Codable, Hashable, Sendable {
    var flags: [String] = []
    /// The app's cue for this turn (seconds into the video), when there was one.
    var cue: Double?
    /// "right" (clockwise seen from above) or "left".
    var direction: String?
    var steps: Int?
    var step_times: [Double]?
    /// First lift of the turn and its last landing.
    var start_s: Double?
    var end_s: Double?
    var turn_s: Double?
    /// From the cue to the last landing (the helper stops the watch a little later, when the person stands still).
    var from_cue_s: Double?
    var angle_deg: Double?
}

struct TurnInPlaceEstimate: Codable, Hashable, Sendable {
    var measure = "turn_in_place"
    var ok = false
    var flags: [String] = []
    var params = MeasureParams.version
    var turns: [TurnEstimate] = []
}

struct BackScratchTrial: Codable, Hashable, Sendable {
    var time: Double
    var flags: [String] = []
    var score_cm: Double?
}

struct BackScratchEstimate: Codable, Hashable, Sendable {
    var measure = "back_scratch"
    var ok = false
    var flags: [String] = []
    var params = MeasureParams.version
    var trials: [BackScratchTrial] = []
    /// "given" or "elbow" (the arm whose elbow is higher is the one over the shoulder).
    var side_method: String?
    /// The hand over the shoulder.
    var side: String?
    /// The better of the last two attempts: + overlap, − gap between the middle fingertips.
    var score_cm: Double?
    /// "up": along the body's up axis (from the legs; no gravity).
    var along: String?
    var scale_method: String?
}

/// A finite number or nil (JSON cannot carry NaN; the Python reference writes null).
private func fin(_ x: Double) -> Double? { x.isFinite ? x : nil }

// MARK: - analysers

enum VideoMeasures {
    typealias P = MeasureParams

    private struct Rep {
        var seatOff: Double
        var standCross: Double
        var fullStand: Double
        var sitCross: Double?
        var seated: Double?
        var peak: Double
        var sitLevel: Double
    }

    private static func coverage(_ b: BodyGeometry) -> Double {
        let n = b.heightRatio.filter { !$0.isNaN }.count
        return b.s.count > 0 ? Double(n) / Double(b.s.count) : 0
    }

    private static func startIndex(_ times: [Double], _ cue: Double?) -> Int {
        guard let cue else { return 0 }
        var i = 0
        while i < times.count && times[i] < cue { i += 1 }
        return max(0, i - 1)
    }

    /// Hysteresis on the smoothed height ratio: ("stand", t) when it rises to standRatio, ("sit", t) when it falls
    /// to sitRatio.
    private static func events(_ times: [Double], _ h: [Double], from start: Int) -> [(kind: String, t: Double)] {
        var state: String?
        var out: [(kind: String, t: Double)] = []
        guard start < h.count else { return out }
        for i in start..<h.count {
            let x = h[i]
            if x.isNaN { continue }
            guard let st = state else { state = x >= P.standRatio ? "stand" : "sit"; continue }
            let prev = i > 0 ? h[i - 1] : Double.nan
            if st == "sit" {
                if x >= P.standRatio {
                    out.append(("stand", !prev.isNaN ? BM.crossingTime(times, h, i, P.standRatio) : times[i]))
                    state = "stand"
                }
            } else if x <= P.sitRatio {
                out.append(("sit", !prev.isNaN ? BM.crossingTime(times, h, i, P.sitRatio) : times[i]))
                state = "sit"
            }
        }
        return out
    }

    private static func nearestIndex(_ times: [Double], _ t: Double) -> Int {
        var best = 0
        for i in 0..<times.count where abs(times[i] - t) < abs(times[best] - t) { best = i }
        return best
    }

    /// Repetitions with the moments a stopwatch would use: seat-off, full stand and, for the following sit,
    /// fully seated. Levels are local (median seated height before the rise; the highest point of that stand).
    private static func refine(_ times: [Double], _ h: [Double], _ events: [(kind: String, t: Double)]) -> [Rep] {
        let n = times.count
        var reps: [Rep] = []
        guard n > 0 else { return reps }
        var prevSit = times[0]
        for (k, e) in events.enumerated() {
            if e.kind != "stand" {
                if e.kind == "sit" { prevSit = e.t }
                continue
            }
            let t = e.t
            let nxt = events[(k + 1)...].first { $0.kind == "sit" }?.t
            let segEnd = nxt ?? times[n - 1]
            let seg = (0..<n).filter { t <= times[$0] && times[$0] <= segEnd && !h[$0].isNaN }
            let before = (0..<n).filter { prevSit <= times[$0] && times[$0] <= t && !h[$0].isNaN && h[$0] <= P.sitRatio }.map { h[$0] }
            if seg.isEmpty || before.isEmpty { continue }
            let peak = seg.map { h[$0] }.max()!
            let sitLvl = BM.median(before)
            let rng = peak - sitLvl
            guard rng > 0 else { continue }
            let full = seg.first { h[$0] >= peak - P.plateau * rng }.map { times[$0] } ?? t
            let i0 = nearestIndex(times, t)
            var seatOff: Double?
            var i = i0
            while i > 0 {
                if !h[i].isNaN && h[i] <= sitLvl + P.plateau * rng {
                    seatOff = i + 1 < n ? BM.crossingTime(times, h, i + 1, sitLvl + P.plateau * rng) : times[i]
                    break
                }
                i -= 1
            }
            var seated: Double?
            if let nxt {
                let afterEnd = events.first { $0.kind == "stand" && $0.t > nxt }?.t ?? times[n - 1]
                let after = (0..<n).filter { nxt <= times[$0] && times[$0] <= afterEnd && !h[$0].isNaN && h[$0] <= P.sitRatio }.map { h[$0] }
                if !after.isEmpty {
                    let lvl = BM.median(after)
                    let target = lvl + P.plateau * (peak - lvl)
                    for i in nearestIndex(times, nxt)..<n where !h[i].isNaN && h[i] <= target {
                        seated = i > 0 ? BM.crossingTime(times, h, i, target) : times[i]
                        break
                    }
                }
            }
            reps.append(Rep(seatOff: seatOff ?? t, standCross: t, fullStand: full, sitCross: nxt, seated: seated,
                            peak: peak, sitLevel: sitLvl))
        }
        return reps
    }

    private static func trunkFlexion(_ b: BodyGeometry, _ i: Int) -> Double {
        guard BM.finite(b.neck[i]), BM.finite(b.hip[i]) else { return .nan }
        let c = BM.dot(BM.unit(b.neck[i] - b.hip[i]), b.up)
        return acos(max(-1.0, min(1.0, c))) * 180 / Double.pi
    }

    /// mode "five" (time to the fifth full stand) or "thirty" (full stands in 30 s from the cue). Without a cue the
    /// timing starts at the first seat-off, which a stopwatch started on "Go" does not.
    static func chairStands(_ s: BodySeries, mode: String, cue: Double?) -> ChairStandEstimate {
        let b = BodyGeometry(s)
        var out = ChairStandEstimate(measure: "chair_" + mode)
        guard coverage(b) >= P.minCoverage, b.legLength > 0 else {
            out.flags.append("low_coverage")
            return out
        }
        let times = s.times
        let h = BM.smooth(b.heightRatio, BM.oddWindow(P.smoothS, b.fps))
        let ev = events(times, h, from: startIndex(times, cue))
        let reps = refine(times, h, ev)
        if BM.percentile(h, 95) < P.standRatio { out.flags.append("never_fully_standing") }
        let start = cue ?? reps.first?.seatOff
        out.start_method = cue != nil ? "cue" : "seat_off"
        out.full_stands = reps.map(\.fullStand)
        out.seat_offs = reps.map(\.seatOff)
        let wrists = [AJ.lWrist.rawValue, AJ.rWrist.rawValue]
        repLoop: for r in reps {
            for (i, t) in times.enumerated() where r.seatOff <= t && t <= r.fullStand && BM.finite(b.neck[i]) {
                let d = wrists.filter { BM.finite(b.j[$0][i]) }.map { BM.norm(b.j[$0][i] - b.neck[i]) }.max() ?? 0
                if d > P.handsOffChest * b.legLength {
                    out.flags.append("hands_off_chest")
                    break repLoop
                }
            }
        }
        var flex: [Double] = []
        for r in reps {
            let vals = times.indices.filter { r.seatOff <= times[$0] && times[$0] <= r.fullStand }.map { trunkFlexion(b, $0) }.filter { !$0.isNaN }
            if let m = vals.max() { flex.append(m) }
        }
        out.max_trunk_flexion_deg = flex.isEmpty ? nil : fin(BM.median(flex))
        out.median_rise_s = reps.isEmpty ? nil : fin(BM.median(reps.map { $0.fullStand - $0.seatOff }))
        out.rise_times_s = reps.map { $0.fullStand - $0.seatOff }
        if s.is3D {
            // How far and how fast the hips rise from seat-off to full stand (model metres; descriptive only — the
            // muscle-power equation uses the standard test time, Scoring.sts5Power / sts30Power).
            let hh = BM.smooth(b.hip.map { BM.finite($0) ? BM.dot($0, b.up) : .nan }, BM.oddWindow(P.smoothS, b.fps))
            var heights: [Double] = [], speeds: [Double] = []
            for r in reps {
                let d = BM.valueAt(times, hh, r.fullStand) - BM.valueAt(times, hh, r.seatOff)
                let dt = r.fullStand - r.seatOff
                if !d.isNaN && dt > 0 {
                    heights.append(d)
                    speeds.append(d / dt)
                }
            }
            out.rise_height_m = heights.isEmpty ? nil : fin(BM.median(heights))
            out.rise_velocity_mps = speeds.isEmpty ? nil : fin(BM.median(speeds))
        }
        if mode == "five" {
            out.count = reps.count
            if let start, reps.count >= 5 {
                out.time_s = reps[4].fullStand - start
                out.ok = true
            } else {
                out.flags.append("fewer_than_five")
            }
            return out
        }
        guard let t0 = start else {
            out.flags.append("no_start")
            return out
        }
        let end = t0 + 30
        if (times.last ?? 0) < end - 0.25 { out.flags.append("clip_shorter_than_30s") }
        var n = ev.filter { $0.kind == "stand" && t0 < $0.t && $0.t <= end }.count
        // STEADI: more than halfway up at the end of the 30 s counts as a stand.
        if let last = ev.filter({ $0.t <= end }).last, last.kind == "sit", !reps.isEmpty {
            let sitLevel = BM.median(reps.map(\.sitLevel))
            let standLevel = BM.median(reps.map(\.peak))
            let xEnd = BM.valueAt(times, h, end)
            if !xEnd.isNaN && xEnd >= (sitLevel + standLevel) / 2 {
                n += 1
                out.flags.append("last_stand_halfway")
            }
        }
        out.count = n
        out.ok = true
        return out
    }

    /// Facing direction in the horizontal plane: the hip axis (left → right) turned by 90° about up.
    private static func headingDeg(_ b: BodyGeometry) -> [Double] {
        (0..<b.s.count).map { (i: Int) -> Double in
            let l = b[.lHip][i], r = b[.rHip][i]
            guard BM.finite(l), BM.finite(r) else { return .nan }
            let fwd = BM.cross(b.up, r - l)
            let (x, y) = b.horizontal(fwd)
            return x * x + y * y > 1e-12 ? atan2(y, x) * 180 / Double.pi : .nan
        }
    }

    /// Times of maximal horizontal ankle separation between t0 and t1 (one per step).
    private static func steps(_ b: BodyGeometry, _ t0: Double, _ t1: Double) -> [Double] {
        var sep: [Double] = []
        for i in 0..<b.s.count {
            let la = b[.lAnkle][i], ra = b[.rAnkle][i]
            if BM.finite(la) && BM.finite(ra) {
                let (dx, dy) = b.horizontal(la - ra)
                sep.append((dx * dx + dy * dy).squareRoot() / b.legLength)
            } else {
                sep.append(.nan)
            }
        }
        sep = BM.smooth(sep, BM.oddWindow(0.1, b.fps))
        let idx = BM.localMaxima(sep, b.s.times, minSeparation: P.stepMinSeparationS, minProminence: P.stepMinProminence)
        return idx.map { b.s.times[$0] }.filter { t0 <= $0 && $0 <= t1 }
    }

    /// Foot movements of either foot overlapping t0–t1, as (lift, land) times sorted by landing: runs where an
    /// ankle's horizontal speed (positions smoothed over footSmoothS, central difference over ±2 frames, in leg
    /// lengths per second) stays at or above footStillSpeed and somewhere reaches footSwingSpeed, with at least
    /// footMinMove leg lengths between the run's ends. The low threshold puts the landing close to when the foot is
    /// down rather than when it starts to slow. swing: another peak speed (the slower steps of a turn on the spot).
    private static func footMoves(_ b: BodyGeometry, _ t0: Double, _ t1: Double, swing: Double? = nil) -> [(lift: Double, land: Double)] {
        let times = b.s.times, n = b.s.count, L = b.legLength
        let thr = swing ?? P.footSwingSpeed
        let win = BM.oddWindow(P.footSmoothS, b.fps)
        var moves: [(lift: Double, land: Double)] = []
        for ankle in [AJ.lAnkle, AJ.rAnkle] {
            let xy: [(Double, Double)] = b[ankle].map { BM.finite($0) ? b.horizontal($0) : (Double.nan, Double.nan) }
            let xs = BM.smooth(xy.map { $0.0 }, win)
            let ys = BM.smooth(xy.map { $0.1 }, win)
            var speed = [Double](repeating: .nan, count: n)
            if n > 4 {
                for i in 2..<(n - 2) {
                    let a = i - 2, c = i + 2
                    if !xs[a].isNaN && !xs[c].isNaN && !ys[a].isNaN && !ys[c].isNaN && times[c] > times[a] {
                        speed[i] = hypot(xs[c] - xs[a], ys[c] - ys[a]) / (times[c] - times[a]) / L
                    }
                }
            }
            var i = 0
            while i < n {
                if !(!speed[i].isNaN && speed[i] >= P.footStillSpeed) {
                    i += 1
                    continue
                }
                var j = i
                while j + 1 < n && !speed[j + 1].isNaN && speed[j + 1] >= P.footStillSpeed { j += 1 }
                let fast = (i...j).contains { speed[$0] >= thr }
                if fast && hypot(xs[j] - xs[i], ys[j] - ys[i]) / L >= P.footMinMove && times[j] >= t0 && times[i] <= t1 {
                    moves.append((lift: times[i], land: times[j]))
                }
                i = j + 1
            }
        }
        moves.sort { $0.land != $1.land ? $0.land < $1.land : $0.lift < $1.lift }
        return moves
    }

    /// Stand up, walk to the 3 m line, turn, walk back and sit (STEADI). Ends when fully seated again.
    /// Foot movements of either foot overlapping t0–t1, sorted by landing (for the neurological walking tests).
    static func footMovements(_ b: BodyGeometry, _ t0: Double, _ t1: Double, swing: Double? = nil) -> [(lift: Double, land: Double)] {
        footMoves(b, t0, t1, swing: swing)
    }

    static func tug(_ s: BodySeries, cue: Double?) -> TUGEstimate {
        let b = BodyGeometry(s)
        var out = TUGEstimate()
        guard coverage(b) >= P.minCoverage, b.legLength > 0 else {
            out.flags.append("low_coverage")
            return out
        }
        let times = s.times
        let h = BM.smooth(b.heightRatio, BM.oddWindow(P.smoothS, b.fps))
        let ev = events(times, h, from: startIndex(times, cue))
        let reps = refine(times, h, ev)
        guard let first = reps.first, let last = reps.last else {
            out.flags.append("never_stood")
            return out
        }
        if reps.count > 1 { out.flags.append("several_stands") }
        guard last.sitCross != nil, let end = last.seated else {
            out.flags.append("did_not_sit_again")
            return out
        }
        let start = cue ?? first.seatOff
        out.start_method = cue != nil ? "cue" : "seat_off"
        out.time_s = end - start
        out.seat_off_s = first.seatOff
        out.stand_s = first.fullStand
        out.seated_s = end
        out.rise_s = first.fullStand - first.seatOff
        let lastStanding = times.indices.filter { times[$0] < end && !h[$0].isNaN && h[$0] >= P.standRatio }.map { times[$0] }.max() ?? first.fullStand
        out.sit_down_s = end - lastStanding
        if s.is3D {
            let heading = BM.smooth(BM.unwrapDeg(headingDeg(b)), BM.oddWindow(0.3, b.fps))
            let ref = BM.valueAt(times, heading, first.fullStand)
            var ta: Double?, tb: Double?
            if !ref.isNaN {
                for (i, t) in times.enumerated() {
                    if t <= first.fullStand || t >= end || heading[i].isNaN { continue }
                    let d = abs(heading[i] - ref)
                    if ta == nil && d >= P.turnStartDeg { ta = t }
                    if ta != nil && d >= P.turnEndDeg { tb = t; break }
                }
            }
            if let ta, let tb {
                out.walk_out_s = ta - first.fullStand
                out.turn_s = tb - ta
                out.return_and_sit_s = end - tb
                // Arm swing out and back: each arm is the nearer one once in a side view (3D).
                if s.metric {
                    let go = armSwing(b, first.fullStand + 0.3, ta)
                    let back = armSwing(b, tb, min(tb + (ta - first.fullStand), lastStanding))
                    if let go { out.arm_swing_out_cm = ArmSwing(left: go.left, right: go.right) }
                    if let back { out.arm_swing_back_cm = ArmSwing(left: back.left, right: back.right) }
                    if let go, let back, go.near != back.near {
                        let near = go.near == "left" ? ArmSwing(left: go.left, right: back.right) : ArmSwing(left: back.left, right: go.right)
                        out.arm_swing_near_cm = near
                        out.arm_swing_asymmetry_pct = fin(armSwingAsymmetry(near.left, near.right))
                    }
                }
                // Steps of the turn: the landings after the last one still facing the walk-out direction (within
                // turnStepsFromDeg) up to the first one turned at least turnStepsToDeg. Foot movements, not ankle
                // separation: in a turn the feet stay close together. Very small shuffling steps (under about 10 cm)
                // can be missed. Descriptive — no published cut-off.
                let lands = footMoves(b, first.fullStand, lastStanding).map { $0.land }
                let turned = lands.map { abs(BM.valueAt(times, heading, $0) - ref) }
                let pre = lands.indices.filter { lands[$0] <= ta && !turned[$0].isNaN && turned[$0] <= P.turnStepsFromDeg }
                let post = lands.indices.filter { lands[$0] > ta && !turned[$0].isNaN && turned[$0] >= P.turnStepsToDeg }
                if let p0 = pre.last, let p1 = post.first {
                    out.turn_steps = p1 - p0
                    out.turn_step_times = Array(lands[(p0 + 1)...p1])
                } else {
                    out.flags.append("turn_steps_not_found")
                }
            } else {
                out.flags.append("turn_not_found")
            }
        }
        let st = steps(b, first.fullStand, lastStanding)
        out.steps = st.count
        if st.count >= 3 { out.cadence_spm = 60 * Double(st.count - 1) / (st[st.count - 1] - st[0]) }
        out.ok = true
        return out
    }

    /// The foot to lift in each one-leg stance (named by the standing leg).
    private static let liftedFoot: [String: Int] = ["single_leg_left": AJ.rAnkle.rawValue, "single_leg_right": AJ.lAnkle.rawValue]

    /// The app sets each window's start when the person is in position (STEADI: begin timing when steady).
    /// One-leg stances: the higher foot at the start is the lifted one; when it is not the one the app asked to
    /// lift, the hold is still measured (on the foot actually lifted) and flagged other_foot_lifted.
    static func balance(_ s: BodySeries, windows: [BalanceWindow]) -> [BalanceEstimate] {
        let b = BodyGeometry(s)
        let times = s.times
        let L = b.legLength
        var results: [BalanceEstimate] = []
        let ankles = [AJ.lAnkle.rawValue, AJ.rAnkle.rawValue]
        for w in windows {
            var r = BalanceEstimate(stance: w.stance, start: w.start, planned: w.planned)
            let t0 = w.start, t1 = w.start + w.planned
            let idx = times.indices.filter { t0 <= times[$0] && times[$0] <= t1 + 1e-9 }
            guard let lastIdx = idx.last, L > 0 else {
                r.flags.append("no_frames")
                results.append(r)
                continue
            }
            let refIdx = idx.filter { times[$0] <= t0 + 0.5 }
            var refs: [Int: Vec3] = [:]
            for side in ankles {
                let pts = refIdx.map { b.j[side][$0] }.filter(BM.finite)
                if !pts.isEmpty { refs[side] = Vec3(BM.median(pts.map(\.x)), BM.median(pts.map(\.y)), BM.median(pts.map(\.z))) }
            }
            var lifted: Int?
            if w.stance.hasPrefix("single_leg") {
                let hl = BM.median(refIdx.map { b.j[ankles[0]][$0] }.filter(BM.finite).map { BM.dot($0, b.up) })
                let hr = BM.median(refIdx.map { b.j[ankles[1]][$0] }.filter(BM.finite).map { BM.dot($0, b.up) })
                if !hl.isNaN && !hr.isNaN { lifted = hl > hr ? ankles[0] : ankles[1] }
                if lifted == nil || abs(hl - hr) / L < P.footDown * 2 {
                    r.flags.append("foot_not_lifted")
                } else if let lifted {
                    r.lifted = lifted == ankles[0] ? "left" : "right"
                    if let asked = liftedFoot[w.stance], asked != lifted { r.flags.append("other_foot_lifted") }
                }
            }
            var lostAt: Double?
            var runStart: Double?
            for i in idx {
                var bad = false
                for side in ankles where side != lifted {
                    guard let ref = refs[side], BM.finite(b.j[side][i]) else { continue }
                    let (dx, dy) = b.horizontal(b.j[side][i] - ref)
                    if (dx * dx + dy * dy).squareRoot() / L > P.footMoved { bad = true }
                }
                if let lifted, BM.finite(b.j[ankles[0]][i]), BM.finite(b.j[ankles[1]][i]) {
                    let stance = lifted == ankles[0] ? ankles[1] : ankles[0]
                    let gap = (BM.dot(b.j[lifted][i], b.up) - BM.dot(b.j[stance][i], b.up)) / L
                    if gap < P.footDown { bad = true }
                }
                if bad {
                    if runStart == nil { runStart = times[i] }
                    if let rs = runStart, times[i] - rs >= P.holdPersistS - 1e-9 {
                        lostAt = rs
                        break
                    }
                } else {
                    runStart = nil
                }
            }
            let hold = lostAt.map { $0 - t0 } ?? (min(t1, times[lastIdx]) - t0)
            r.hold_s = max(0, hold)
            r.held_full = lostAt == nil && times[lastIdx] >= t1 - 0.1
            let held = idx.filter { lostAt == nil || times[$0] < lostAt! }
            // Hip-midpoint sway in the horizontal plane, smoothed first so keypoint jitter is not read as sway.
            let win = BM.oddWindow(P.swaySmoothS, b.fps)
            let xs = BM.smooth(held.map { BM.finite(b.hip[$0]) ? b.horizontal(b.hip[$0]).0 : .nan }, win)
            let ys = BM.smooth(held.map { BM.finite(b.hip[$0]) ? b.horizontal(b.hip[$0]).1 : .nan }, win)
            let pts = zip(xs, ys).filter { !$0.0.isNaN && !$0.1.isNaN }
            if pts.count >= 5 {
                let mx = BM.mean(pts.map { $0.0 }), my = BM.mean(pts.map { $0.1 })
                r.sway_rms = fin(BM.mean(pts.map { ($0.0 - mx) * ($0.0 - mx) + ($0.1 - my) * ($0.1 - my) }).squareRoot() * 100)
                r.sway_unit = s.metric ? "cm" : "percent_frame_height"
            }
            results.append(r)
        }
        return results
    }

    /// Metres per series unit. 3D tracks are in metres already (InstantHMR's own body scale); with the person's
    /// height they are rescaled. 2D tracks need the height.
    private static func metricScale(_ b: BodyGeometry, heightM: Double?) -> (Double, String) {
        guard let heightM else { return b.s.metric ? (1, "model") : (.nan, "none") }
        let useHeels = b[.lHeel].contains(where: BM.finite)
        var vals: [Double] = []
        for i in 0..<b.s.count where !b.kneeAngle[i].isNaN && b.kneeAngle[i] >= 150 {
            let nose = b[.nose][i]
            let feet = (useHeels ? [AJ.lHeel, AJ.rHeel] : [AJ.lAnkle, AJ.rAnkle]).map { b[$0][i] }.filter(BM.finite)
            if BM.finite(nose), let low = feet.map({ BM.dot($0, b.up) }).min() {
                vals.append(BM.dot(nose, b.up) - low)
            }
        }
        guard vals.count >= 5 else { return b.s.metric ? (1, "model") : (.nan, "none") }
        let ratio = useHeels ? P.noseToHeelOverHeight : P.noseToAnkleOverHeight
        return (heightM / (BM.median(vals) / ratio), "height")
    }

    /// Usual-pace walk from a standing start (WS/T 887 appendix C): from the start until the leading heel passes the
    /// distance line, the toes starting at the 0 m line.
    static func walk(_ s: BodySeries, cue: Double?, heightM: Double?, distanceM: Double = 4.0) -> WalkEstimate {
        let b = BodyGeometry(s)
        var out = WalkEstimate()
        guard coverage(b) >= P.minCoverage, b.legLength > 0 else {
            out.flags.append("low_coverage")
            return out
        }
        let (k, how) = metricScale(b, heightM: heightM)
        out.scale_method = how
        guard !k.isNaN else {
            out.flags.append("needs_height_for_2d")
            return out
        }
        let times = s.times, n = s.count
        let pel: [(Double, Double)] = b.hip.map { BM.finite($0) ? b.horizontal($0) : (.nan, .nan) }
        let valid = (0..<n).filter { !pel[$0].0.isNaN }
        guard valid.count >= 10 else {
            out.flags.append("low_coverage")
            return out
        }
        let head = Array(valid.prefix(max(3, b.fps.isFinite ? Int(0.5 * b.fps) : 3)))
        let p0 = (BM.median(head.map { pel[$0].0 }), BM.median(head.map { pel[$0].1 }))
        var far = valid[0]
        var farD = -1.0
        for i in valid {
            let d = (pel[i].0 - p0.0) * (pel[i].0 - p0.0) + (pel[i].1 - p0.1) * (pel[i].1 - p0.1)
            if d > farD { farD = d; far = i }
        }
        let d = (pel[far].0 - p0.0, pel[far].1 - p0.1)
        let dn = (d.0 * d.0 + d.1 * d.1).squareRoot()
        guard dn * k >= 1.0 else {
            out.flags.append("walked_less_than_1m")
            return out
        }
        let u = (d.0 / dn, d.1 / dn)
        func along(_ v: Vec3) -> Double {
            let (x, y) = b.horizontal(v)
            return (x * u.0 + y * u.1) * k
        }
        let pelD: [Double] = (0..<n).map { i in
            pel[i].0.isNaN ? .nan : ((pel[i].0 - p0.0) * u.0 + (pel[i].1 - p0.1) * u.1) * k
        }
        let useHeels = b[.lHeel].contains(where: BM.finite)
        var fronts: [Double] = []
        for i in head {
            var cands: [Double] = []
            if useHeels { cands += [AJ.lToe, AJ.rToe].map { b[$0][i] }.filter(BM.finite).map(along) }
            if cands.isEmpty {
                cands += [AJ.lAnkle, AJ.rAnkle].map { b[$0][i] }.filter(BM.finite).map { along($0) + P.toeAheadOfAnkleM }
            }
            if let m = cands.max() { fronts.append(m) }
        }
        let startLine = BM.median(fronts)
        var lead: [Double] = []
        for i in 0..<n {
            let c: [Double] = useHeels
                ? [AJ.lHeel, AJ.rHeel].map { b[$0][i] }.filter(BM.finite).map(along)
                : [AJ.lAnkle, AJ.rAnkle].map { b[$0][i] }.filter(BM.finite).map { along($0) - P.ankleAheadOfHeelM }
            lead.append(c.max().map { $0 - startLine } ?? .nan)
        }
        lead = BM.smooth(lead, BM.oddWindow(0.1, b.fps))
        let onset = (0..<n).first { !pelD[$0].isNaN && pelD[$0] > P.walkOnsetM }.map { times[$0] }
        let start = cue ?? onset
        out.start_method = cue != nil ? "cue" : "onset"
        var tCross: Double?
        if n > 1 {
            for i in 1..<n where !lead[i].isNaN && !lead[i - 1].isNaN && lead[i - 1] < distanceM && distanceM <= lead[i] {
                tCross = BM.crossingTime(times, lead, i, distanceM)
                break
            }
        }
        if let start, let tCross, tCross > start {
            out.time_s = tCross - start
            out.speed_mps = distanceM / (tCross - start)
            out.ok = true
        } else {
            out.flags.append("did_not_reach_distance")
        }
        let top = pelD.filter { !$0.isNaN }.max() ?? .nan
        let sel = (0..<n).filter { !pelD[$0].isNaN && pelD[$0] >= 1.0 && pelD[$0] <= top - 0.5 }
        if sel.count >= 5, times[sel[sel.count - 1]] - times[sel[0]] >= 1.0 {
            let tm = BM.mean(sel.map { times[$0] }), xm = BM.mean(sel.map { pelD[$0] })
            let num = sel.map { (times[$0] - tm) * (pelD[$0] - xm) }.reduce(0, +)
            let den = sel.map { (times[$0] - tm) * (times[$0] - tm) }.reduce(0, +)
            out.steady_speed_mps = den > 0 ? fin(num / den) : nil
        }
        let st = steps(b, onset ?? times[0], times[n - 1])
        out.steps = st.count
        if st.count >= 3 {
            out.cadence_spm = 60 * Double(st.count - 1) / (st[st.count - 1] - st[0])
            let iv = zip(st.dropFirst(), st).map { $0 - $1 }
            out.step_time_cv = iv.count >= 2 ? fin(BM.std(iv) / BM.mean(iv)) : nil
        }
        var amp: [String: Double] = [:]
        for (side, wrist) in [("left", AJ.lWrist), ("right", AJ.rWrist)] {
            let rel = (0..<n).filter { BM.finite(b[wrist][$0]) && BM.finite(b.hip[$0]) && !pelD[$0].isNaN && pelD[$0] > 0.3 }
                .map { along(b[wrist][$0] - b.hip[$0]) }
            if rel.count >= 10 { amp[side] = (BM.percentile(rel, 95) - BM.percentile(rel, 5)) * 100 }
        }
        if let l = amp["left"], let r = amp["right"] {
            out.arm_swing_cm = ArmSwing(left: l, right: r)
            let big = max(l, r)
            out.arm_swing_difference = big > 0 ? fin(abs(l - r) / big) : nil
            out.arm_swing_asymmetry_pct = fin(armSwingAsymmetry(l, r))
        }
        out.near_arm = nearArm(b, head: head, far: far)
        return out
    }

    /// Zifchock's symmetry angle as used for arm swing (Isaias 2012; Lewek 2010): |45° − atan(L/R)| / 90° × 100.
    static func armSwingAsymmetry(_ left: Double, _ right: Double) -> Double {
        guard !left.isNaN, !right.isNaN, left > 0 || right > 0 else { return .nan }
        return abs(45.0 - atan2(left, right) * 180 / Double.pi) / 90.0 * 100.0
    }

    /// The arm nearer the phone in a side view: walking towards the picture's right shows the right side (camera
    /// x is the picture's right in 3D and 2D alike).
    private static func nearArm(_ b: BodyGeometry, head: [Int], far: Int) -> String {
        let x0 = BM.median(head.filter { BM.finite(b.hip[$0]) }.map { b.hip[$0].x })
        return b.hip[far].x - x0 > 0 ? "right" : "left"
    }

    /// Arm swing between t0 and t1 (3D, metres): each wrist's range (5th–95th percentile) relative to the pelvis along
    /// the walking direction, in cm, and the arm nearer the phone; nil when the pelvis moved under 1 m.
    private static func armSwing(_ b: BodyGeometry, _ t0: Double, _ t1: Double) -> (left: Double, right: Double, near: String)? {
        let times = b.s.times
        let sel = (0..<b.s.count).filter { t0 <= times[$0] && times[$0] <= t1 && BM.finite(b.hip[$0]) }
        guard sel.count >= 10 else { return nil }
        let n = max(3, sel.count / 10)
        let a = sel.prefix(n).map { b.horizontal(b.hip[$0]) }
        let c = sel.suffix(n).map { b.horizontal(b.hip[$0]) }
        let d = (BM.median(c.map { $0.0 }) - BM.median(a.map { $0.0 }), BM.median(c.map { $0.1 }) - BM.median(a.map { $0.1 }))
        let dn = (d.0 * d.0 + d.1 * d.1).squareRoot()
        guard dn >= 1.0 else { return nil }
        let u = (d.0 / dn, d.1 / dn)
        var amp: [String: Double] = [:]
        for (side, wrist) in [("left", AJ.lWrist), ("right", AJ.rWrist)] {
            var rel: [Double] = []
            for i in sel where BM.finite(b[wrist][i]) {
                let (x, y) = b.horizontal(b[wrist][i] - b.hip[i])
                rel.append(x * u.0 + y * u.1)
            }
            if rel.count >= 10 { amp[side] = (BM.percentile(rel, 95) - BM.percentile(rel, 5)) * 100 }
        }
        guard let l = amp["left"], let r = amp["right"] else { return nil }
        let x0 = BM.median(sel.prefix(n).map { b.hip[$0].x })
        let x1 = BM.median(sel.suffix(n).map { b.hip[$0].x })
        return (l, r, x1 - x0 > 0 ? "right" : "left")
    }

    /// Welch: Hann window, 50% overlap, one-sided density (units²/Hz), mean over segments. Plain DFT.
    static func psd(_ x: [Double], fs: Double, nper: Int) -> (freqs: [Double], power: [Double]) {
        guard nper >= 2 else { return ([], []) }
        let hop = nper / 2
        let w = (0..<nper).map { 0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(nper)) }
        let wss = w.map { $0 * $0 }.reduce(0, +)
        let nf = nper / 2 + 1
        var acc = [Double](repeating: 0, count: nf)
        var segs = 0
        var start = 0
        while start + nper <= x.count {
            let raw = Array(x[start..<(start + nper)])
            let m = raw.reduce(0, +) / Double(nper)
            let seg = (0..<nper).map { (raw[$0] - m) * w[$0] }
            for k in 0..<nf {
                var re = 0.0, im = 0.0
                for t in 0..<nper {
                    let ang = 2 * Double.pi * Double(k) * Double(t) / Double(nper)
                    re += seg[t] * cos(ang)
                    im -= seg[t] * sin(ang)
                }
                var p = (re * re + im * im) / (fs * wss)
                if k > 0 && Double(k) < Double(nper) / 2 { p *= 2 }
                acc[k] += p
            }
            segs += 1
            start += hop
        }
        guard segs > 0 else { return ([], []) }
        return ((0..<nf).map { Double($0) * fs / Double(nper) }, acc.map { $0 / Double(segs) })
    }

    /// Rhythmic movement of each hand relative to its forearm (wrist − elbow), 3–12 Hz.
    static func tremor(_ s: BodySeries, start: Double? = nil, end: Double? = nil) -> TremorEstimate {
        var out = TremorEstimate()
        let fs = s.fps()
        guard !fs.isNaN, fs >= P.tremorMinFPS else {
            out.flags.append("frame_rate_too_low")
            return out
        }
        let idx = s.times.indices.filter { (start == nil || s.times[$0] >= start!) && (end == nil || s.times[$0] <= end!) }
        guard let i0 = idx.first, let i1 = idx.last, s.times[i1] - s.times[i0] >= P.tremorMinSeconds else {
            out.flags.append("too_short")
            return out
        }
        let times = idx.map { s.times[$0] }
        let nper = BM.roundInt(P.tremorSegmentS * fs)
        let lo = P.tremorBand.0, hi = min(P.tremorBand.1, 0.45 * fs)
        for (side, wr, el) in [("left", AJ.lWrist, AJ.lElbow), ("right", AJ.rWrist, AJ.rElbow)] {
            let dims = s.is3D ? 3 : 2
            let cols: [[Double]] = (0..<dims).map { c in
                BM.fillGaps(idx.map { s.xyz[$0][wr.rawValue][c] - s.xyz[$0][el.rawValue][c] }, times, maxGap: 0.2)
            }
            let missing = (0..<idx.count).filter { i in cols.contains { $0[i].isNaN } }.count
            if Double(missing) > 0.2 * Double(idx.count) {
                out.sides[side] = TremorSide(flags: ["low_coverage"])
                continue
            }
            var acc: [Double]?
            var freqs: [Double] = []
            for col in cols {
                let c = col.map { $0.isNaN ? 0 : $0 }
                let trend = BM.smooth(c, BM.oddWindow(1.0, fs))
                let hp = zip(c, trend).map { $0 - $1 }
                let (f, p) = psd(hp, fs: fs, nper: nper)
                freqs = f
                if let prev = acc { acc = zip(prev, p).map { $0 + $1 } } else { acc = p }
            }
            guard let total = acc, freqs.count > 1, total.count == freqs.count else {
                out.sides[side] = TremorSide(flags: ["no_band"])
                continue
            }
            let band = freqs.indices.filter { lo <= freqs[$0] && freqs[$0] <= hi }
            guard var kmax = band.first else {
                out.sides[side] = TremorSide(flags: ["no_band"])
                continue
            }
            for k in band where total[k] > total[kmax] { kmax = k }
            var f0 = freqs[kmax]
            if kmax > 0 && kmax < total.count - 1 {
                let a = total[kmax - 1], bb = total[kmax], c = total[kmax + 1]
                let den = a - 2 * bb + c
                if den != 0 { f0 += 0.5 * (a - c) / den * (freqs[1] - freqs[0]) }
            }
            let med = BM.median(band.map { total[$0] })
            let prom = med > 0 ? total[kmax] / med : Double.nan
            let df = freqs[1] - freqs[0]
            let pw = total.indices.filter { abs(freqs[$0] - freqs[kmax]) <= 1.0 }.map { total[$0] }.reduce(0, +) * df
            out.sides[side] = TremorSide(frequency_hz: fin(f0), prominence: fin(prom),
                                         rhythmic: !prom.isNaN && prom >= P.tremorProminence,
                                         rms: fin(pw.squareRoot() * (s.metric ? 1000 : 100)),
                                         rms_unit: s.metric ? "mm" : "percent_frame_height")
        }
        return out
    }

    // MARK: Senior Fitness Test items

    /// The side whose signal moves more (95th − 5th percentile); right on a tie or when neither moves.
    private static func sideByRange(_ left: [Double], _ right: [Double]) -> String {
        let rl = BM.percentile(left, 95) - BM.percentile(left, 5)
        let rr = BM.percentile(right, 95) - BM.percentile(right, 5)
        return !rl.isNaN && (rr.isNaN || rl > rr) ? "left" : "right"
    }

    private static func coverageOf(_ x: [Double]) -> Double {
        x.isEmpty ? 0 : Double(x.filter { !$0.isNaN }.count) / Double(x.count)
    }

    private struct Curl {
        var t: Double
        var onset: Double
        var min: Double
    }

    /// 30 s arm curl. A curl counts when the elbow, straight before (angle at or above curlExtendedDeg), bends to
    /// curlFlexedDeg or less; an arm more than halfway up from its straight to its curled level when the 30 s end
    /// counts too. side "left" / "right" (the arm with the weight), or nil for the arm that moves more. Without a cue
    /// the timing starts when the arm first leaves the straight position.
    static func armCurl(_ s: BodySeries, cue: Double?, side: String? = nil, duration: Double = 30) -> ArmCurlEstimate {
        let b = BodyGeometry(s)
        var out = ArmCurlEstimate()
        let times = s.times, n = s.count
        let win = BM.oddWindow(P.curlSmoothS, b.fps)
        func elbowAngles(_ sh: AJ, _ el: AJ, _ wr: AJ) -> [Double] {
            let raw: [Double] = (0..<n).map { i in
                let ps = b[sh][i], pe = b[el][i], pw = b[wr][i]
                return BM.finite(ps) && BM.finite(pe) && BM.finite(pw) ? BM.angleDeg(ps - pe, pw - pe) : .nan
            }
            return BM.smooth(raw, win)
        }
        let angL = elbowAngles(.lShoulder, .lElbow, .lWrist), angR = elbowAngles(.rShoulder, .rElbow, .rWrist)
        let sd: String
        if let side {
            sd = side
            out.side_method = "given"
        } else {
            sd = sideByRange(angL, angR)
            out.side_method = "range"
        }
        out.side = sd
        let isLeft = sd == "left"
        let a = isLeft ? angL : angR
        if !s.is3D { out.flags.append("view_dependent_2d") }     // a 2D elbow angle is right only in a side view
        guard coverageOf(a) >= P.minCoverage else {
            out.flags.append("low_coverage")
            return out
        }
        let flex = P.curlFlexedDeg, ext = P.curlExtendedDeg
        // Hysteresis: "down" (straight, a curl may count) and "up" (counted; must straighten first). An arm that is
        // not straight at the start has to straighten before its first curl counts.
        var state0: String?
        var state: String?
        var events: [(t: Double, kind: String)] = []
        var curls: [Curl] = []
        var bottoms: [Double] = []           // highest angle of each straight phase that a curl followed
        var leave: Double?
        var curMax = Double.nan
        var cur: Int?                        // index in curls of the curl being tracked
        let i0 = startIndex(times, cue)
        if i0 < n {
            for i in i0..<n {
                let x = a[i]
                if x.isNaN { continue }
                let prev = i > 0 ? a[i - 1] : Double.nan
                guard let st = state else {
                    state = x >= ext ? "down" : "up"
                    state0 = state
                    curMax = x >= ext ? x : .nan
                    continue
                }
                if st == "down" {
                    if !prev.isNaN && prev >= ext && ext > x { leave = BM.crossingTime(times, a, i, ext) }
                    curMax = curMax.isNaN ? x : max(curMax, x)
                    if x <= flex {
                        let t = !prev.isNaN ? BM.crossingTime(times, a, i, flex) : times[i]
                        curls.append(Curl(t: t, onset: leave ?? t, min: x))
                        cur = curls.count - 1
                        bottoms.append(curMax)
                        events.append((t: t, kind: "curl"))
                        state = "up"
                    }
                } else {
                    if let c = cur { curls[c].min = min(curls[c].min, x) }
                    if x >= ext {
                        let t = !prev.isNaN ? BM.crossingTime(times, a, i, ext) : times[i]
                        events.append((t: t, kind: "down"))
                        state = "down"
                        curMax = x
                        leave = nil
                    }
                }
            }
        }
        let start = cue ?? curls.first?.onset
        out.start_method = cue != nil ? "cue" : "onset"
        guard let start else {
            out.flags.append("no_start")
            return out
        }
        let end = start + duration
        if (times.last ?? 0) < end - 0.25 { out.flags.append("clip_shorter_than_30s") }
        let counted = curls.filter { start < $0.t && $0.t <= end }
        out.curl_times = counted.map(\.t)
        var count = counted.count
        let top = curls.isEmpty ? flex : BM.median(curls.map(\.min))
        let bottom = bottoms.isEmpty ? ext : BM.median(bottoms)
        var stateEnd = state0
        for e in events {
            if e.t > end { break }
            stateEnd = e.kind == "curl" ? "up" : "down"
        }
        let xEnd = BM.valueAt(times, a, end)
        if stateEnd == "down" && !xEnd.isNaN && xEnd <= (top + bottom) / 2 {
            count += 1
            out.flags.append("last_curl_halfway")
        }
        out.count = count
        out.top_angle_deg = curls.isEmpty ? nil : fin(top)
        out.bottom_angle_deg = bottoms.isEmpty ? nil : fin(bottom)
        // The upper arm should stay still beside the body: its angle from straight down, range within each curl.
        let shJ: AJ = isLeft ? .lShoulder : .rShoulder, elJ: AJ = isLeft ? .lElbow : .rElbow
        let down = b.up * -1.0
        let ua: [Double] = (0..<n).map { i in
            BM.finite(b[elJ][i]) && BM.finite(b[shJ][i]) ? BM.angleDeg(b[elJ][i] - b[shJ][i], down) : .nan
        }
        var swings: [Double] = []
        for c in counted {
            let nxt = events.first { $0.kind == "down" && $0.t > c.t }?.t ?? end
            let vals = (0..<n).filter { c.onset <= times[$0] && times[$0] <= nxt && !ua[$0].isNaN }.map { ua[$0] }
            if let hi = vals.max(), let lo = vals.min() { swings.append(hi - lo) }
        }
        out.upper_arm_swing_deg = swings.isEmpty ? nil : fin(BM.median(swings))
        if !swings.isEmpty && BM.median(swings) > P.curlUpperArmDeg { out.flags.append("upper_arm_moving") }
        out.ok = true
        return out
    }

    /// Up from the frames (before `before`, if given) where each knee is straight (at least 160°): the mean
    /// direction ankle midpoint → hip midpoint. nil with fewer than 5 such frames.
    private static func standingUp(_ b: BodyGeometry, before: Double? = nil) -> Vec3? {
        var acc = Vec3(0, 0, 0), n = 0
        for t in 0..<b.s.count {
            if let before, b.s.times[t] >= before { break }
            let kl = BodyGeometry.kneeAngle(b[.lHip][t], b[.lKnee][t], b[.lAnkle][t])
            let kr = BodyGeometry.kneeAngle(b[.rHip][t], b[.rKnee][t], b[.rAnkle][t])
            if !kl.isNaN && !kr.isNaN && kl >= 160 && kr >= 160 && BM.finite(b.hip[t]) && BM.finite(b.ankle[t]) {
                let u = BM.unit(b.hip[t] - b.ankle[t])
                if BM.finite(u) {
                    acc += u
                    n += 1
                }
            }
        }
        let u = n >= 5 ? BM.unit(acc) : BM.nanVec
        return BM.finite(u) ? u : nil
    }

    /// Knee height above where it hangs, in thigh lengths: 1 + (knee − hip)·up / thigh, the thigh the upper quartile
    /// of the hip–knee distance (foreshortened frames read short).
    private static func kneeRise(_ b: BodyGeometry, left: Bool) -> [Double] {
        let hip = b[left ? .lHip : .rHip], knee = b[left ? .lKnee : .rKnee]
        let lens = zip(hip, knee).filter { BM.finite($0.0) && BM.finite($0.1) }.map { BM.norm($0.0 - $0.1) }
        let thigh = lens.isEmpty ? Double.nan : BM.percentile(lens, 75)
        guard thigh > 0 else { return [Double](repeating: .nan, count: b.s.count) }
        return zip(hip, knee).map { h, q in BM.finite(h) && BM.finite(q) ? 1.0 + BM.dot(q - h, b.up) / thigh : .nan }
    }

    private struct Lift {
        var start: Double
        var peakT: Double
        var peak: Double
        var targetT: Double?
        var end: Double?
    }

    /// Knee lifts by hysteresis: one starts when the rise reaches stepLiftRise and ends when it falls back to
    /// stepResetRise. Each: start, peak time and height, the time it reached the target (or nil), end.
    private static func lifts(_ times: [Double], _ r: [Double]) -> [Lift] {
        let hi = P.stepLiftRise, lo = P.stepResetRise, target = P.stepTargetRise
        var out: [Lift] = []
        var cur: Lift?
        for i in 0..<r.count {
            let x = r[i]
            if x.isNaN { continue }
            let prev = i > 0 ? r[i - 1] : Double.nan
            if cur == nil {
                guard !prev.isNaN && prev < hi && hi <= x else { continue }
                cur = Lift(start: BM.crossingTime(times, r, i, hi), peakT: times[i], peak: x, targetT: nil, end: nil)
            }
            guard var c = cur else { continue }
            if x > c.peak {
                c.peak = x
                c.peakT = times[i]
            }
            if c.targetT == nil && x >= target {
                c.targetT = !prev.isNaN && prev < target ? BM.crossingTime(times, r, i, target) : times[i]
            }
            if x <= lo {
                c.end = !prev.isNaN ? BM.crossingTime(times, r, i, lo) : times[i]
                out.append(c)
                cur = nil
            } else {
                cur = c
            }
        }
        if let c = cur { out.append(c) }
        return out
    }

    /// Smoothed knee rises and lifts of both legs ([left, right]) and the first lift's start (at or after the cue).
    private static func stepLifts(_ b: BodyGeometry, win: Int, cue: Double?) -> (rise: [[Double]], lifts: [[Lift]], first: Double?) {
        let rise = [BM.smooth(kneeRise(b, left: true), win), BM.smooth(kneeRise(b, left: false), win)]
        let lf = rise.map { lifts(b.s.times, $0) }
        let first = lf.flatMap { $0 }.map(\.start).filter { cue == nil || $0 >= cue! }.min()
        return (rise, lf, first)
    }

    /// 2 min step in place. The score is the number of times the right knee reaches the target height
    /// (stepTargetRise); the left knee's count and the lifts that stayed below the target are reported too. Without a
    /// cue the timing starts when the first knee lift starts.
    static func stepInPlace(_ s: BodySeries, cue: Double?, duration: Double = 120) -> StepTestEstimate {
        var b = BodyGeometry(s)
        var out = StepTestEstimate()
        let times = s.times
        out.up_method = s.is3D ? "body" : "camera"
        if !s.is3D {
            // From the front a knee lifting towards the camera looks lower than it is (perspective): 2D needs a side view.
            out.flags.append("view_dependent_2d")
        }
        guard b.legLength > 0 else {
            out.flags.append("low_coverage")
            return out
        }
        let win = BM.oddWindow(P.stepSmoothS, b.fps)
        var found = stepLifts(b, win: win, cue: cue)
        if s.is3D {
            // During a march one foot is nearly always lifting forward, which tilts the body's up (estimateUp)
            // backwards and lowers every lift. Take up from standing still before the first lift instead.
            if let t1 = found.first, let up = standingUp(b, before: t1 - 0.2) {
                b.reorient(up)
                out.up_method = "standing"
                found = stepLifts(b, win: win, cue: cue)
            }
        }
        guard min(coverageOf(found.rise[0]), coverageOf(found.rise[1])) >= P.minCoverage else {
            out.flags.append("low_coverage")
            return out
        }
        let start = cue ?? found.first
        out.start_method = cue != nil ? "cue" : "first_lift"
        guard let start else {
            out.flags.append("no_start")
            return out
        }
        let end = start + duration
        if (times.last ?? 0) < end - 0.25 { out.flags.append("clip_shorter_than_2min") }
        var peaks: [Double] = []
        for (k, ls) in found.lifts.enumerated() {          // 0 left, 1 right
            let inside = ls.filter { start < $0.peakT && $0.peakT <= end }
            let reached = inside.filter { l in l.targetT.map { start < $0 && $0 <= end } ?? false }
            let medianPeak = inside.isEmpty ? nil : fin(BM.median(inside.map(\.peak)))
            if k == 1 {
                out.count = reached.count
                out.right_lifts = inside.count
                out.right_short = inside.count - reached.count
                out.right_median_peak_rise = medianPeak
            } else {
                out.left_count = reached.count
                out.left_lifts = inside.count
                out.left_short = inside.count - reached.count
                out.left_median_peak_rise = medianPeak
            }
            peaks += inside.map(\.peakT)
        }
        let covered = min(end, times[times.count - 1]) - start
        out.lifts_per_min = covered > 0 ? fin(60.0 * Double(peaks.count) / covered) : nil
        peaks.sort()
        let gaps = zip(peaks.dropFirst(), peaks).map { $0 - $1 }
        out.longest_pause_s = gaps.max().flatMap(fin)
        let rightLifts = out.right_lifts ?? 0, rightShort = out.right_short ?? 0
        if rightLifts >= 4 && Double(rightShort) > P.stepShortShare * Double(rightLifts) {
            out.flags.append("right_knee_often_short")
        }
        out.ok = true
        return out
    }

    /// Chair sit-and-reach: how far the middle fingertips (the mean of the two hands) are past (+) or short of (−)
    /// the toe tip, in cm, measured along the extended leg (the median hip → ankle direction), as a ruler laid along
    /// the shin reads it. Body points only: neither gravity nor the phone's tilt enters. A trial's score is its best
    /// held reach: the highest median position over any reachHoldS window in which the extended knee stays straight
    /// (the tester reads the reach while it is held; a median ignores a brief bounce forward and, unlike a minimum,
    /// is not pulled down by keypoint noise). The better of the last two trials is the result (earlier ones are the
    /// practice). 3D only — a 2D track has no fingertips or
    /// toes. Model metres: a scale error of a few per cent moves a reach of ±10 cm by under half a centimetre, below
    /// the test's half-inch resolution, so no height rescaling.
    static func sitReach(_ s: BodySeries, side: String? = nil) -> SitReachEstimate {
        let g = BodyGeometry(s)
        var out = SitReachEstimate()
        guard s.is3D else {
            out.flags.append("needs_3d")
            return out
        }
        let times = s.times, n = s.count
        let win = BM.oddWindow(P.reachSmoothS, g.fps)
        let kneeL = BM.smooth((0..<n).map { BodyGeometry.kneeAngle(g[.lHip][$0], g[.lKnee][$0], g[.lAnkle][$0]) }, win)
        let kneeR = BM.smooth((0..<n).map { BodyGeometry.kneeAngle(g[.rHip][$0], g[.rKnee][$0], g[.rAnkle][$0]) }, win)
        let sd: String
        if let side {
            sd = side
            out.side_method = "given"
        } else {
            let ml = BM.median(kneeL), mr = BM.median(kneeR)
            sd = !ml.isNaN && (mr.isNaN || ml > mr) ? "left" : "right"
            out.side_method = "knee"           // the straighter leg is the extended one
        }
        out.side = sd
        let isLeft = sd == "left"
        let hip = g[isLeft ? .lHip : .rHip], ankle = g[isLeft ? .lAnkle : .rAnkle], toe = g[isLeft ? .lToe : .rToe]
        let dirs = (0..<n).filter { BM.finite(ankle[$0]) && BM.finite(hip[$0]) }.map { BM.unit(ankle[$0] - hip[$0]) }
            .filter(BM.finite)
        let leg = dirs.isEmpty ? BM.nanVec
            : BM.unit(Vec3(BM.median(dirs.map(\.x)), BM.median(dirs.map(\.y)), BM.median(dirs.map(\.z))))
        guard BM.finite(leg) else {
            out.flags.append("low_coverage")
            return out
        }
        func ahead(_ i: Int, _ joint: AJ) -> Double {
            let p = g[joint][i]
            guard BM.finite(p), BM.finite(toe[i]) else { return .nan }
            return BM.dot(p - toe[i], leg)
        }
        let left = (0..<n).map { ahead($0, .lFinger) }
        let right = (0..<n).map { ahead($0, .rFinger) }
        var reach = zip(left, right).map { BM.mean([$0, $1]) }
        guard coverageOf(reach) >= P.minCoverage else {
            out.flags.append("low_coverage")
            return out
        }
        reach = BM.smooth(BM.fillGaps(reach, times, maxGap: 0.3), win)
        let kn = isLeft ? kneeL : kneeR
        let hold = P.reachHoldS
        var held = [Double](repeating: .nan, count: n)       // median reach over [t, t + hold]
        var heldOK = [Double](repeating: .nan, count: n)     // the same where the extended knee stays straight throughout
        for i in 0..<n {
            var vals: [Double] = []
            var kmin = Double.nan
            var j = i
            var complete = false, gap = false
            while j < n && times[j] <= times[i] + hold + 1e-9 {
                if reach[j].isNaN {
                    gap = true
                    break
                }
                vals.append(reach[j])
                if !kn[j].isNaN { kmin = kmin.isNaN ? kn[j] : min(kmin, kn[j]) }
                complete = times[j] >= times[i] + hold - 1e-9
                j += 1
            }
            if complete && !gap && !vals.isEmpty {
                held[i] = BM.median(vals)
                if !kmin.isNaN && kmin >= P.reachKneeStraightDeg { heldOK[i] = held[i] }
            }
        }
        let peaks = BM.localMaxima(held, times, minSeparation: P.reachMinSeparationS, minProminence: P.reachMinProminenceM)
        for (q, p) in peaks.enumerated() {
            let loT = q > 0 ? (times[peaks[q - 1]] + times[p]) / 2 : times[0]
            let hiT = q + 1 < peaks.count ? (times[p] + times[peaks[q + 1]]) / 2 : times[n - 1]
            let span = (0..<n).filter { loT <= times[$0] && times[$0] <= hiT }
            var trial = SitReachTrial(time: times[p])
            var scoreI: Int?                   // the first window with the trial's best straight-knee reach
            for i in span where !heldOK[i].isNaN {
                if let si = scoreI, !(heldOK[i] > heldOK[si]) { continue }
                scoreI = i
            }
            trial.reach_cm = scoreI.flatMap { fin(heldOK[$0] * 100) }
            let topHeld = span.filter { !held[$0].isNaN }.map { held[$0] }.max() ?? .nan
            let topAny = span.filter { !reach[$0].isNaN }.map { reach[$0] }.max() ?? .nan
            trial.peak_reach_cm = fin(topAny * 100)
            if scoreI == nil || topHeld > heldOK[scoreI!] + 0.01 { trial.flags.append("knee_bent") }
            if !topAny.isNaN && topAny - topHeld > P.reachNotHeldM { trial.flags.append("not_held") }
            if let si = scoreI {
                let gap = (0..<n).filter { times[si] <= times[$0] && times[$0] <= times[si] + hold && !left[$0].isNaN && !right[$0].isNaN }
                    .map { abs(left[$0] - right[$0]) }
                if !gap.isEmpty && BM.median(gap) > P.reachHandsUnevenM { trial.flags.append("hands_uneven") }
            }
            out.trials.append(trial)
        }
        // Two practice reaches come first (SFT): with more than two, the last two are the test trials.
        if peaks.count > 2 { out.flags.append("more_than_two_reaches") }
        var best: SitReachTrial?
        for trial in out.trials.suffix(2) {
            guard let r = trial.reach_cm else { continue }
            if best == nil || r > (best?.reach_cm ?? -Double.infinity) { best = trial }
        }
        guard let best else {
            out.flags.append(peaks.isEmpty ? "no_reach" : "no_reach_held")
            return out
        }
        out.reach_cm = best.reach_cm
        out.along = "leg"
        out.scale_method = "model"
        out.ok = true
        return out
    }

    /// TURN 180: standing, turn round on the spot and stand still; the app's next cue turns back the other way.
    /// A turn is found where the heading comes turnFoundDeg round from the standing heading (the median over
    /// turnRefS before the cue, or after the previous turn without cues). Its steps are the foot landings from the
    /// first after the last landing still facing the start (within turnStepsFromDeg) to the last before the feet
    /// rest for turnRestS, the closing step included, as a tester counts them. turn_s runs from that first lift to
    /// the last landing; from_cue_s from the cue to the last landing (the helper stops the watch when the person
    /// stands still, a little later). Direction: right = clockwise seen from above. 3D only: the heading needs the
    /// hips in depth. Very small, slow steps (under about 8 cm) can be missed. Recorded for the clinician; no
    /// published cut-off is applied.
    static func turnInPlace(_ s: BodySeries, cues: [Double]?) -> TurnInPlaceEstimate {
        let b = BodyGeometry(s)
        var out = TurnInPlaceEstimate()
        guard s.is3D else {
            out.flags.append("needs_3d")
            return out
        }
        guard coverage(b) >= P.minCoverage, b.legLength > 0 else {
            out.flags.append("low_coverage")
            return out
        }
        let times = s.times, n = s.count
        let heading = BM.smooth(BM.unwrapDeg(headingDeg(b)), BM.oddWindow(0.3, b.fps))
        let moves = footMoves(b, times[0], times[n - 1], swing: P.turnSwingSpeed)
        let span = P.turnRefS
        func headingOver(_ t0: Double, _ t1: Double) -> Double {
            let vals = (0..<n).filter { t0 - 1e-9 <= times[$0] && times[$0] <= t1 + 1e-9 && !heading[$0].isNaN }.map { heading[$0] }
            return vals.isEmpty ? .nan : BM.median(vals)
        }
        let withCues = !(cues ?? []).isEmpty
        var segments: [(from: Double, until: Double, isCue: Bool)]
        if withCues {
            let cs = (cues ?? []).sorted()
            segments = cs.indices.map { (from: cs[$0], until: $0 + 1 < cs.count ? cs[$0 + 1] : times[n - 1] + 1, isCue: true) }
        } else {
            segments = [(from: times[0], until: times[n - 1] + 1, isCue: false)]
        }
        while !segments.isEmpty && out.turns.count < 6 {
            let (tFrom, tUntil, isCue) = segments.removeFirst()
            var ref = isCue ? headingOver(tFrom - span, tFrom) : .nan
            if ref.isNaN { ref = headingOver(tFrom, tFrom + span) }
            var turn = TurnEstimate()
            if isCue { turn.cue = tFrom }
            var tFound: Double?
            if !ref.isNaN {
                for i in 0..<n where tFrom <= times[i] && times[i] < tUntil && !heading[i].isNaN
                    && abs(heading[i] - ref) >= P.turnFoundDeg {
                    tFound = times[i]
                    break
                }
            }
            guard let found = tFound else {
                if isCue {
                    turn.flags.append("turn_not_found")
                    out.turns.append(turn)
                }
                continue
            }
            turn.direction = BM.valueAt(times, heading, found) > ref ? "left" : "right"
            let seg = moves.filter { tFrom <= $0.land && $0.land < tUntil }
            let turned = seg.map { abs(BM.valueAt(times, heading, $0.land) - ref) }
            let pre = seg.indices.filter { seg[$0].land <= found && !turned[$0].isNaN && turned[$0] <= P.turnStepsFromDeg }
            let first = pre.last.map { $0 + 1 } ?? 0
            var last: Int?
            if first < seg.count {
                for k in first..<seg.count {
                    let later = seg[(k + 1)...].map { $0.lift }
                    let rests = later.isEmpty || later.min()! - seg[k].land > P.turnRestS
                    if seg[k].land >= found && rests {
                        last = k
                        break
                    }
                }
            }
            let end: Double
            if let last, first <= last {
                let steps = Array(seg[first...last])
                end = steps[steps.count - 1].land
                let start = steps.map { $0.lift }.min()!
                turn.steps = steps.count
                turn.step_times = steps.map { $0.land }
                turn.start_s = start
                turn.end_s = end
                turn.turn_s = end - start
                if isCue { turn.from_cue_s = end - tFrom }
            } else {
                turn.flags.append("turn_steps_not_found")
                end = found
            }
            let finalHeading = headingOver(end, end + span)
            turn.angle_deg = fin(abs(finalHeading - ref))
            out.turns.append(turn)
            if !isCue { segments.append((from: end + 1e-6, until: tUntil, isCue: false)) }
        }
        let anySteps = out.turns.contains { $0.steps != nil }
        if !withCues && out.turns.count > 2 { out.flags.append("more_than_two_turns") }
        if out.turns.isEmpty || out.turns.allSatisfy({ $0.direction == nil }) {
            out.flags.append("no_turn")
            return out
        }
        out.ok = anySteps
        return out
    }

    /// Back scratch (SFT), standing: one hand over its shoulder and down the back, the other up the back from the
    /// waist. Score: the overlap (+) or gap (−) of the two middle fingertips along the body's up axis (estimated
    /// from the legs, as everywhere: no gravity), in cm; the tester lines the fingers up before measuring, so the
    /// sideways distance between them is not part of the score but flagged when large. side: the hand over the
    /// shoulder (else the arm whose elbow is higher). An attempt: in position — that elbow above its shoulder and
    /// both fingertips behind the neck — for scratchMinS; its score is the best median over scratchHoldS. The
    /// better of the last two attempts is the result (two practice attempts come first). 3D only, and
    /// experimental: behind the back the fingertips are often hidden from the camera, and the model then guesses.
    static func backScratch(_ s: BodySeries, side: String? = nil) -> BackScratchEstimate {
        let b = BodyGeometry(s)
        var out = BackScratchEstimate()
        guard s.is3D else {
            out.flags.append("needs_3d")
            return out
        }
        guard coverage(b) >= P.minCoverage, b.legLength > 0 else {
            out.flags.append("low_coverage")
            return out
        }
        let times = s.times, n = s.count, L = b.legLength, up = b.up
        func rise(_ left: Bool, _ i: Int) -> Double {
            let e = b[left ? .lElbow : .rElbow][i], sh = b[left ? .lShoulder : .rShoulder][i]
            return BM.finite(e) && BM.finite(sh) ? BM.dot(e - sh, up) / L : .nan
        }
        let sd: String
        if let side {
            sd = side
            out.side_method = "given"
        } else {
            let rl = (0..<n).map { rise(true, $0) }.filter { !$0.isNaN }
            let rr = (0..<n).map { rise(false, $0) }.filter { !$0.isNaN }
            let ml = rl.isEmpty ? Double.nan : BM.percentile(rl, 90)
            let mr = rr.isEmpty ? Double.nan : BM.percentile(rr, 90)
            sd = !ml.isNaN && (mr.isNaN || ml > mr) ? "left" : "right"
            out.side_method = "elbow"
        }
        out.side = sd
        let overLeft = sd == "left"
        let tipO = b[overLeft ? .lFinger : .rFinger], tipU = b[overLeft ? .rFinger : .lFinger]
        func behind(_ i: Int, _ p: Vec3) -> Double {
            let neck = b[.neck][i], lh = b[.lHip][i], rh = b[.rHip][i]
            guard BM.finite(p), BM.finite(neck), BM.finite(lh), BM.finite(rh) else { return .nan }
            let fwd = BM.unit(BM.cross(up, rh - lh))
            return BM.finite(fwd) ? -BM.dot(p - neck, fwd) : .nan
        }
        var score = [Double](repeating: .nan, count: n)
        var sideways = [Double](repeating: .nan, count: n)
        for i in 0..<n {
            let ro = rise(overLeft, i)
            let bo = behind(i, tipO[i]), bu = behind(i, tipU[i])
            guard !ro.isNaN, !bo.isNaN, !bu.isNaN else { continue }
            if ro >= P.scratchElbowUp && bo >= P.scratchBehindM && bu >= P.scratchBehindM {
                let d = tipU[i] - tipO[i]
                score[i] = BM.dot(d, up)
                let (hx, hy) = b.horizontal(d)
                sideways[i] = hypot(hx, hy)
            }
        }
        let sm = BM.smooth(score, BM.oddWindow(P.scratchSmoothS, b.fps))
        // Attempts: runs in position, bridging gaps of up to 0.3 s.
        var runs: [(Int, Int)] = []
        var i = 0
        while i < n {
            if sm[i].isNaN {
                i += 1
                continue
            }
            var j = i, k = i + 1
            while k < n {
                if !sm[k].isNaN {
                    j = k
                    k += 1
                } else if times[k] - times[j] <= 0.3 {
                    k += 1
                } else {
                    break
                }
            }
            if times[j] - times[i] >= P.scratchMinS - 1e-9 { runs.append((i, j)) }
            i = k
        }
        let hold = P.scratchHoldS
        for (a, z) in runs {
            var bestI: Int?
            var bestV = Double.nan
            for q in a...z {
                if times[q] + hold > times[z] + 1e-9 { break }
                let vals = (q...z).filter { times[$0] <= times[q] + hold + 1e-9 && !sm[$0].isNaN }.map { sm[$0] }
                if !vals.isEmpty {
                    let v = BM.median(vals)
                    if bestI == nil || v > bestV {
                        bestI = q
                        bestV = v
                    }
                }
            }
            var trial = BackScratchTrial(time: times[a])
            if let bi = bestI {
                trial.score_cm = fin(bestV * 100)
                let gap = (bi...z).filter { times[$0] <= times[bi] + hold + 1e-9 && !sideways[$0].isNaN }.map { sideways[$0] }
                if !gap.isEmpty && BM.median(gap) > P.scratchSidewaysM { trial.flags.append("fingers_apart_sideways") }
            }
            out.trials.append(trial)
        }
        guard !out.trials.isEmpty else {
            out.flags.append("no_attempt")
            return out
        }
        if out.trials.count > 2 { out.flags.append("more_than_two_attempts") }
        let tests = out.trials.suffix(2).filter { $0.score_cm != nil }
        guard var best = tests.first else {
            out.flags.append("no_attempt")
            return out
        }
        for t in tests.dropFirst() where (t.score_cm ?? -.infinity) > (best.score_cm ?? -.infinity) { best = t }
        out.score_cm = best.score_cm
        out.along = "up"
        out.scale_method = "model"
        out.ok = true
        return out
    }
}
