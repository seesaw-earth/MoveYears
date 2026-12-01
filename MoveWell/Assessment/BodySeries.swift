// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// A body keypoint time series for the video estimates, and the numerical helpers they share. Mirrors
// Research/elder-assessment/elder/series.py line by line (no library smoothing, no FFT) so the two agree.
//
// Coordinates
//   3D (InstantHMR): metres, camera frame (x right, y down, z forward); `metric` is true.
//   2D (YOLO fallback): x × aspect and y, both in units of the frame height, z = 0; `metric` is false.
// Missing keypoints are NaN. No gravity is used: "up" is estimated from the body itself (estimateUp), so the
// phone's tilt does not matter for 3D tracks.
// Foundation only (SIMD3 is in the standard library).

import Foundation

typealias Vec3 = SIMD3<Double>

/// The 26 keypoints the measures use (AssessmentJoint order = the Python JOINTS list). The middle fingertips and
/// the last six — the index fingertips (finger-to-nose) and the knuckles at the base of the index and little
/// fingers (the turn of the palm in the arm-drift hold) — come from InstantHMR only; a YOLO track leaves them
/// missing, as do older fixtures, whose rows stop after the first 20.
enum AJ: Int, CaseIterable, Sendable {
    case nose, neck, lShoulder, rShoulder, lElbow, rElbow, lWrist, rWrist
    case lHip, rHip, lKnee, rKnee, lAnkle, rAnkle, lHeel, rHeel, lToe, rToe
    case lFinger, rFinger
    case lIndexTip, rIndexTip, lIndexBase, rIndexBase, lPinkyBase, rPinkyBase

    static let count = 26
    static let names = ["nose", "neck", "lShoulder", "rShoulder", "lElbow", "rElbow", "lWrist", "rWrist",
                        "lHip", "rHip", "lKnee", "rKnee", "lAnkle", "rAnkle", "lHeel", "rHeel", "lToe", "rToe",
                        "lFinger", "rFinger", "lIndexTip", "rIndexTip", "lIndexBase", "rIndexBase", "lPinkyBase",
                        "rPinkyBase"]
}

struct BodySeries: Sendable {
    var times: [Double]
    /// T × AJ.count points.
    var xyz: [[Vec3]]
    var is3D: Bool
    var metric: Bool
    var source: String = "app"

    var count: Int { times.count }

    func fps() -> Double {
        var steps: [Double] = []
        if count > 1 {
            for i in 1..<count where times[i] > times[i - 1] { steps.append(times[i] - times[i - 1]) }
        }
        let dt = BM.median(steps)
        return dt.isFinite && dt > 0 ? 1 / dt : .nan
    }
}

/// Body-measure math (names follow the Python reference).
enum BM {
    static let nanVec = Vec3(.nan, .nan, .nan)

    static func finite(_ v: Vec3) -> Bool { v.x.isFinite && v.y.isFinite && v.z.isFinite }
    static func dot(_ a: Vec3, _ b: Vec3) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
    static func cross(_ a: Vec3, _ b: Vec3) -> Vec3 {
        Vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }
    static func norm(_ a: Vec3) -> Double { (dot(a, a)).squareRoot() }
    static func unit(_ a: Vec3) -> Vec3 {
        let n = norm(a)
        return n > 1e-12 ? a * (1.0 / n) : nanVec
    }
    static func mid(_ a: Vec3, _ b: Vec3) -> Vec3 { (a + b) * 0.5 }

    static func angleDeg(_ a: Vec3, _ b: Vec3) -> Double {
        let na = norm(a), nb = norm(b)
        guard na > 1e-12, nb > 1e-12 else { return .nan }
        let c = max(-1.0, min(1.0, dot(a, b) / (na * nb)))
        return acos(c) * 180 / Double.pi
    }

    // MARK: statistics

    /// Linear interpolation between closest ranks (numpy "linear", R type 7) over the finite values.
    static func percentile(_ values: [Double], _ q: Double) -> Double {
        let v = values.filter { $0.isFinite }.sorted()
        if v.isEmpty { return .nan }
        if v.count == 1 { return v[0] }
        let pos = Double(v.count - 1) * q / 100.0
        let lo = Int(pos.rounded(.down))
        let hi = min(lo + 1, v.count - 1)
        return v[lo] + (v[hi] - v[lo]) * (pos - Double(lo))
    }

    static func median(_ values: [Double]) -> Double { percentile(values, 50) }

    static func mean(_ values: [Double]) -> Double {
        let v = values.filter { $0.isFinite }
        return v.isEmpty ? .nan : v.reduce(0, +) / Double(v.count)
    }

    /// Population standard deviation of the finite values.
    static func std(_ values: [Double]) -> Double {
        let v = values.filter { $0.isFinite }
        guard v.count >= 2 else { return .nan }
        let m = v.reduce(0, +) / Double(v.count)
        return (v.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(v.count)).squareRoot()
    }

    /// Python's int(round(x)): round half to even.
    static func roundInt(_ x: Double) -> Int { x.isFinite ? Int(x.rounded(.toNearestOrEven)) : 0 }

    static func oddWindow(_ seconds: Double, _ fps: Double) -> Int {
        let n = max(1, roundInt(seconds * fps))
        return n % 2 == 1 ? n : n + 1
    }

    /// Centred moving average over the finite values in the window (NaN where none are).
    static func smooth(_ x: [Double], _ win: Int) -> [Double] {
        let h = win / 2
        var out = [Double](repeating: .nan, count: x.count)
        for i in 0..<x.count {
            var s = 0.0, n = 0
            let lo = max(0, i - h), hi = min(x.count, i + h + 1)
            if lo < hi {
                for j in lo..<hi where !x[j].isNaN { s += x[j]; n += 1 }
            }
            out[i] = n > 0 ? s / Double(n) : .nan
        }
        return out
    }

    /// Linear interpolation across runs of NaN no longer than maxGap seconds (between finite neighbours).
    static func fillGaps(_ x: [Double], _ times: [Double], maxGap: Double) -> [Double] {
        var out = x
        let n = x.count
        var i = 0
        while i < n {
            if !out[i].isNaN { i += 1; continue }
            var j = i
            while j < n && out[j].isNaN { j += 1 }
            if i > 0 && j < n && times[j] - times[i - 1] <= maxGap {
                let a = out[i - 1], b = out[j], t0 = times[i - 1], t1 = times[j]
                for k in i..<j { out[k] = a + (b - a) * (times[k] - t0) / (t1 - t0) }
            }
            i = j
        }
        return out
    }

    /// Time between frames i−1 and i where x crosses level (linear).
    static func crossingTime(_ times: [Double], _ x: [Double], _ i: Int, _ level: Double) -> Double {
        let a = x[i - 1], b = x[i]
        if a.isNaN || b.isNaN || a == b { return times[i] }
        let f = max(0.0, min(1.0, (level - a) / (b - a)))
        return times[i - 1] + f * (times[i] - times[i - 1])
    }

    /// Linear interpolation of x at time t (NaN outside or across a NaN).
    static func valueAt(_ times: [Double], _ x: [Double], _ t: Double) -> Double {
        guard let first = times.first, let last = times.last, t >= first, t <= last else { return .nan }
        for i in 1..<times.count where times[i] >= t {
            let a = x[i - 1], b = x[i]
            if a.isNaN || b.isNaN { return .nan }
            if times[i] == times[i - 1] { return b }
            return a + (b - a) * (t - times[i - 1]) / (times[i] - times[i - 1])
        }
        return x[x.count - 1]
    }

    /// Local maxima at least minSeparation s apart (taller first) with at least minProminence.
    static func localMaxima(_ x: [Double], _ times: [Double], minSeparation: Double, minProminence: Double) -> [Int] {
        let n = x.count
        guard n >= 3 else { return [] }
        var keep: [Int] = []
        for i in 1..<(n - 1) {
            guard !x[i].isNaN, !x[i - 1].isNaN, !x[i + 1].isNaN, x[i] > x[i - 1], x[i] >= x[i + 1] else { continue }
            var leftMin = x[i]
            var j = i - 1
            while j >= 0 && !(!x[j].isNaN && x[j] > x[i]) {
                if !x[j].isNaN { leftMin = min(leftMin, x[j]) }
                j -= 1
            }
            var rightMin = x[i]
            j = i + 1
            while j < n && !(!x[j].isNaN && x[j] > x[i]) {
                if !x[j].isNaN { rightMin = min(rightMin, x[j]) }
                j += 1
            }
            if x[i] - max(leftMin, rightMin) >= minProminence { keep.append(i) }
        }
        keep.sort { x[$0] != x[$1] ? x[$0] > x[$1] : $0 < $1 }
        var chosen: [Int] = []
        for i in keep where chosen.allSatisfy({ abs(times[i] - times[$0]) >= minSeparation }) { chosen.append(i) }
        return chosen.sorted()
    }

    static func unwrapDeg(_ a: [Double]) -> [Double] {
        var out: [Double] = []
        var prev: Double?
        var offset = 0.0
        for x in a {
            if x.isNaN { out.append(.nan); continue }
            if let p = prev {
                var d = x + offset - p
                while d > 180 { offset -= 360; d -= 360 }
                while d < -180 { offset += 360; d += 360 }
            }
            out.append(x + offset)
            prev = x + offset
        }
        return out
    }
}

/// Gap-filled joints and the derived body signals the measures share.
struct BodyGeometry {
    let s: BodySeries
    /// Joint index → T points (short gaps filled).
    var j: [[Vec3]]
    var hip: [Vec3]
    var ankle: [Vec3]
    var neck: [Vec3]
    var legLength: Double
    var kneeAngle: [Double]
    var up = Vec3(0, -1, 0)
    var e1 = Vec3(1, 0, 0)
    var e2 = Vec3(0, 0, 1)
    /// (hip − ankle)·up / leg length.
    var heightRatio: [Double]
    var fps: Double

    subscript(_ joint: AJ) -> [Vec3] { j[joint.rawValue] }

    func horizontal(_ v: Vec3) -> (Double, Double) { (BM.dot(v, e1), BM.dot(v, e2)) }

    static func jointSeries(_ s: BodySeries, _ joint: Int, maxGap: Double = 0.5) -> [Vec3] {
        var cols = (0..<3).map { c in s.xyz.map { joint < $0.count ? $0[joint][c] : .nan } }
        if s.is3D {
            cols = cols.map { BM.fillGaps($0, s.times, maxGap: maxGap) }
        } else {
            let x = BM.fillGaps(cols[0], s.times, maxGap: maxGap)
            let y = BM.fillGaps(cols[1], s.times, maxGap: maxGap)
            let z = (0..<s.count).map { (!x[$0].isNaN && !y[$0].isNaN) ? 0.0 : Double.nan }
            cols = [x, y, z]
        }
        return (0..<s.count).map { Vec3(cols[0][$0], cols[1][$0], cols[2][$0]) }
    }

    static func mids(_ a: [Vec3], _ b: [Vec3]) -> [Vec3] {
        zip(a, b).map { p, q in BM.finite(p) && BM.finite(q) ? BM.mid(p, q) : (BM.finite(p) ? p : q) }
    }

    static func kneeAngle(_ hip: Vec3, _ knee: Vec3, _ ankle: Vec3) -> Double {
        guard BM.finite(hip), BM.finite(knee), BM.finite(ankle) else { return .nan }
        return BM.angleDeg(hip - knee, ankle - knee)
    }

    init(_ s: BodySeries) {
        // Everything is computed into locals first (no use of self before all properties are set).
        let jj: [[Vec3]] = (0..<AJ.count).map { BodyGeometry.jointSeries(s, $0) }
        let hipM = BodyGeometry.mids(jj[AJ.lHip.rawValue], jj[AJ.rHip.rawValue])
        let ankleM = BodyGeometry.mids(jj[AJ.lAnkle.rawValue], jj[AJ.rAnkle.rawValue])
        var neckM: [Vec3] = []
        for t in 0..<s.count {
            var n = jj[AJ.neck.rawValue][t]
            if !BM.finite(n) {
                let ls = jj[AJ.lShoulder.rawValue][t], rs = jj[AJ.rShoulder.rawValue][t]
                n = BM.finite(ls) && BM.finite(rs) ? BM.mid(ls, rs) : BM.nanVec
            }
            neckM.append(n)
        }
        let sides: [(Int, Int, Int)] = [(AJ.lHip.rawValue, AJ.lKnee.rawValue, AJ.lAnkle.rawValue),
                                         (AJ.rHip.rawValue, AJ.rKnee.rawValue, AJ.rAnkle.rawValue)]
        var legs: [Double] = []
        var ka: [Double] = []
        for t in 0..<s.count {
            var per: [Double] = []
            var angles: [Double] = []
            for (h, k, a) in sides {
                let ph = jj[h][t], pk = jj[k][t], pa = jj[a][t]
                if BM.finite(ph) && BM.finite(pk) && BM.finite(pa) { per.append(BM.norm(ph - pk) + BM.norm(pk - pa)) }
                angles.append(BodyGeometry.kneeAngle(ph, pk, pa))
            }
            if !per.isEmpty { legs.append(per.reduce(0, +) / Double(per.count)) }
            ka.append(BM.mean(angles))
        }
        // Upper quartile: foreshortened frames read short.
        let L = legs.isEmpty ? Double.nan : BM.percentile(legs, 75)
        let upV = BodyGeometry.estimateUp(s: s, kneeAngle: ka, hip: hipM, ankle: ankleM, neck: neckM)
        let axes = BodyGeometry.horizontalAxes(upV)
        let hr = BodyGeometry.heightRatios(hip: hipM, ankle: ankleM, up: upV, legLength: L)
        self.s = s
        self.fps = s.fps()
        self.j = jj
        self.hip = hipM
        self.ankle = ankleM
        self.neck = neckM
        self.legLength = L
        self.kneeAngle = ka
        self.up = upV
        self.e1 = axes.0
        self.e2 = axes.1
        self.heightRatio = hr
    }

    /// (hip − ankle)·up / leg length per frame (NaN where either point is missing or the leg length is not > 0).
    static func heightRatios(hip: [Vec3], ankle: [Vec3], up: Vec3, legLength L: Double) -> [Double] {
        (0..<hip.count).map { t in
            BM.finite(hip[t]) && BM.finite(ankle[t]) && L > 0 ? BM.dot(hip[t] - ankle[t], up) / L : .nan
        }
    }

    /// Set up, the horizontal axes and the hip height ratio for that up (series.reorient): a measure may estimate a
    /// better up for its own movement, e.g. the step test from standing still before the first lift.
    mutating func reorient(_ newUp: Vec3) {
        up = newUp
        (e1, e2) = BodyGeometry.horizontalAxes(newUp)
        heightRatio = BodyGeometry.heightRatios(hip: hip, ankle: ankle, up: newUp, legLength: legLength)
    }

    /// 3D: the mean direction ankles → hips over frames with straight knees (≥ 160°), else hips → neck.
    /// 2D: image up (the phone is upright on a stand).
    static func estimateUp(s: BodySeries, kneeAngle: [Double], hip: [Vec3], ankle: [Vec3], neck: [Vec3]) -> Vec3 {
        guard s.is3D else { return Vec3(0, -1, 0) }
        var acc = Vec3(0, 0, 0), n = 0
        for t in 0..<s.count where !kneeAngle[t].isNaN && kneeAngle[t] >= 160 && BM.finite(hip[t]) && BM.finite(ankle[t]) {
            let u = BM.unit(hip[t] - ankle[t])
            if BM.finite(u) { acc += u; n += 1 }
        }
        if n < 5 {
            acc = Vec3(0, 0, 0); n = 0
            for t in 0..<s.count where BM.finite(hip[t]) && BM.finite(neck[t]) {
                let u = BM.unit(neck[t] - hip[t])
                if BM.finite(u) { acc += u; n += 1 }
            }
        }
        let u = n > 0 ? BM.unit(acc) : BM.nanVec
        return BM.finite(u) ? u : Vec3(0, -1, 0)
    }

    /// Two unit vectors spanning the plane perpendicular to up: e1 from the camera's x axis, e2 = up × e1.
    static func horizontalAxes(_ up: Vec3) -> (Vec3, Vec3) {
        let x = Vec3(1, 0, 0)
        var e1 = BM.unit(x - up * BM.dot(x, up))
        if !BM.finite(e1) {
            let z = Vec3(0, 0, 1)
            e1 = BM.unit(z - up * BM.dot(z, up))
        }
        return (e1, BM.unit(BM.cross(up, e1)))
    }
}
