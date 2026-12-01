// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The two touchscreen tests, measured by the phone itself (no camera). Mirrors
// Research/elder-assessment/elder/touch.py; Tests/AssessmentKitTests checks the two agree number for number.
//
//   taps   – two-target tapping: the index finger taps two circles in turn, as fast and as accurately as possible,
//            for 30 s per hand (iMotor's two-target test; the BRAIN test's kinesia, akinesia and incoordination
//            scores are the keyboard counterparts): taps, hits, alternation errors, rate, interval variability, how
//            long the finger stays down, distance from the target centre, and the change from the first to the last
//            10 s
//   spiral – tracing an Archimedean spiral with the index finger, from the centre outwards: time, speed, distance
//            from the line, and any rhythmic wobble (dominant frequency and size, 3–12 Hz)
//
// Lengths: screen points converted at mmPerPt (iPhones show about 6.0–6.5 points per millimetre; comparisons are
// made on the same phone). Recorded for the doctor and never scored. Foundation only.

import Foundation

enum TouchParams {
    static let mmPerPt = 0.16
    static let tapPartS = 10.0
    static let spiralRateHz = 60.0
    static let spiralDetrendS = 0.5
    static let spiralSegmentS = 2.0
    static let spiralBand = (3.0, 12.0)
    static let spiralProminence = 5.0
    static let spiralMinS = 2.0
    static let version = "v1"
}

/// One touch: when the finger came down and lifted (seconds from Go) and where it came down (screen points).
struct TouchTap: Codable, Hashable, Sendable {
    var down: Double
    var up: Double
    var x: Double
    var y: Double
}

/// A target circle (screen points).
struct TouchTarget: Codable, Hashable, Sendable {
    var x: Double
    var y: Double
    var r: Double
}

/// One sample of the finger's trace (seconds from the first touch, screen points, the stroke it belongs to).
struct TracePoint: Codable, Hashable, Sendable {
    var t: Double
    var x: Double
    var y: Double
    var stroke: Int = 0
}

/// The spiral shown on the screen: radius a·θ from the centre (θ in radians, turning clockwise on the screen).
struct SpiralTemplate: Codable, Hashable, Sendable {
    var cx: Double
    var cy: Double
    var a: Double
    var turns: Double
    var clockwise = true
}

struct TapResult: Codable, Hashable, Sendable {
    var measure = "taps"
    var flags: [String] = []
    var params = TouchParams.version
    var taps: Int?
    var hits: Int?
    var misses: Int?
    /// Two hits in a row on the same circle.
    var alternation_errors: Int?
    var rate_hz: Double?
    /// Mean distance from the nearer circle's centre (mm).
    var error_mm: Double?
    /// How long the finger stayed down (ms).
    var dwell_ms: Double?
    var interval_ms: Double?
    var interval_cv: Double?
    /// Taps in the last 10 s against the first 10 s (%).
    var change_pct: Double?
}

struct SpiralResult: Codable, Hashable, Sendable {
    var measure = "spiral"
    var flags: [String] = []
    var params = TouchParams.version
    var lifts: Int?
    var duration_s: Double?
    var length_mm: Double?
    var speed_mm_s: Double?
    var turns: Double?
    /// Mean distance from the line, and its spread (mm).
    var error_mm: Double?
    var error_sd_mm: Double?
    /// The strongest rhythm in the distance from the line, 3–12 Hz: frequency, how much it stands out, size (mm).
    var wobble_hz: Double?
    var wobble_prominence: Double?
    var wobble_rhythmic: Bool?
    var wobble_mm: Double?
}

private func fin(_ x: Double) -> Double? { x.isFinite ? x : nil }

enum TouchMeasures {
    typealias P = TouchParams

    /// taps: the touches of one hand; targets: the two circles; duration: the test's length (s).
    static func taps(_ events: [TouchTap], targets: [TouchTarget], duration: Double, mmPerPt: Double = P.mmPerPt) -> TapResult {
        var out = TapResult()
        let ev = events.filter { 0 <= $0.down && $0.down <= duration }
            .sorted { $0.down != $1.down ? $0.down < $1.down : $0.up < $1.up }
        out.taps = ev.count
        guard !ev.isEmpty, targets.count >= 2 else { out.flags.append("no_taps"); return out }
        var hits = 0
        var which: [Int] = []
        var dists: [Double] = []
        for e in ev {
            let d = targets.prefix(2).map { ((e.x - $0.x) * (e.x - $0.x) + (e.y - $0.y) * (e.y - $0.y)).squareRoot() }
            let j = d[0] <= d[1] ? 0 : 1
            dists.append(d[j])
            let inside = d[j] <= targets[j].r
            if inside { hits += 1 }
            which.append(inside ? j : -1)
        }
        out.hits = hits
        out.misses = ev.count - hits
        out.alternation_errors = zip(which, which.dropFirst()).filter { $0.0 >= 0 && $0.0 == $0.1 }.count
        out.rate_hz = fin(Double(ev.count) / duration)
        out.error_mm = fin(BM.mean(dists) * mmPerPt)
        let dw = ev.filter { $0.up >= $0.down }.map { $0.up - $0.down }
        if !dw.isEmpty { out.dwell_ms = fin(BM.mean(dw) * 1000) }
        let iv = zip(ev.dropFirst(), ev).map { $0.down - $1.down }
        if iv.count >= 2 {
            out.interval_ms = fin(BM.mean(iv) * 1000)
            out.interval_cv = fin(BM.std(iv) / BM.mean(iv))
        }
        if duration >= 2 * P.tapPartS {
            let first = ev.filter { $0.down < P.tapPartS }.count
            let last = ev.filter { $0.down >= duration - P.tapPartS }.count
            if first > 0 { out.change_pct = fin(Double(last - first) / Double(first) * 100) }
        }
        return out
    }

    /// Linear interpolation at `rate` Hz from t[0] to t[last] (t increasing, at least two samples).
    static func resample(_ t: [Double], _ x: [Double], rate: Double) -> [Double] {
        var out: [Double] = []
        let n = Int(((t[t.count - 1] - t[0]) * rate).rounded(.down)) + 1
        var j = 0
        for m in 0..<n {
            let tm = t[0] + Double(m) / rate
            while j + 1 < t.count - 1 && t[j + 1] < tm { j += 1 }
            let a = t[j], b = t[j + 1]
            let f = b <= a ? 0.0 : max(0.0, min(1.0, (tm - a) / (b - a)))
            out.append(x[j] + (x[j + 1] - x[j]) * f)
        }
        return out
    }

    /// The finger's trace over the spiral shown (screen points).
    static func spiral(_ points: [TracePoint], template: SpiralTemplate, mmPerPt: Double = P.mmPerPt) -> SpiralResult {
        var out = SpiralResult()
        // Stable by time (Python's sort keeps equal times in their order).
        let pts = points.enumerated().sorted { $0.element.t != $1.element.t ? $0.element.t < $1.element.t : $0.offset < $1.offset }.map(\.element)
        guard pts.count >= 10 else { out.flags.append("too_short"); return out }
        out.lifts = Set(pts.map(\.stroke)).count - 1
        let dur = pts[pts.count - 1].t - pts[0].t
        out.duration_s = fin(dur)
        var length = 0.0
        for (a, b) in zip(pts, pts.dropFirst()) where a.stroke == b.stroke {
            length += ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
        }
        out.length_mm = fin(length * mmPerPt)
        if dur > 0 { out.speed_mm_s = fin(length * mmPerPt / dur) }
        let a = template.a
        let sign = template.clockwise ? 1.0 : -1.0
        var ts: [Double] = [], err: [Double] = [], theta: [Double] = []
        for p in pts {
            let dx = p.x - template.cx, dy = p.y - template.cy
            let r = (dx * dx + dy * dy).squareRoot()
            // Screen y points down, so atan2(dy, dx) grows clockwise.
            var th = sign * atan2(dy, dx)
            if th < 0 { th += 2 * Double.pi }
            let n = max(0, BM.roundInt((r / a - th) / (2 * Double.pi)))
            let tu = th + 2 * Double.pi * Double(n)
            ts.append(p.t)
            theta.append(tu)
            err.append(r - a * tu)
        }
        out.turns = fin(((theta.max() ?? 0) - (theta.min() ?? 0)) / (2 * Double.pi))
        out.error_mm = fin(BM.mean(err.map { abs($0) }) * mmPerPt)
        out.error_sd_mm = fin(BM.std(err) * mmPerPt)
        guard dur >= P.spiralMinS else { out.flags.append("too_short"); return out }
        // Rhythm: the distance from the line, resampled evenly, with its slow trend removed.
        var tt: [Double] = [], ee: [Double] = []
        for (t, e) in zip(ts, err) {
            if let last = tt.last, t <= last { continue }
            tt.append(t)
            ee.append(e)
        }
        guard tt.count >= 10 else { return out }
        let fs = P.spiralRateHz
        let x = resample(tt, ee, rate: fs)
        let trend = BM.smooth(x, BM.oddWindow(P.spiralDetrendS, fs))
        let hp = zip(x, trend).map { $0 - $1 }
        let nper = BM.roundInt(P.spiralSegmentS * fs)
        let (freqs, power) = VideoMeasures.psd(hp, fs: fs, nper: nper)
        let band = freqs.indices.filter { P.spiralBand.0 <= freqs[$0] && freqs[$0] <= P.spiralBand.1 }
        guard var kmax = band.first else { return out }
        for i in band where power[i] > power[kmax] { kmax = i }
        var f0 = freqs[kmax]
        if kmax > 0 && kmax < power.count - 1 {
            let a1 = power[kmax - 1], b1 = power[kmax], c1 = power[kmax + 1]
            let den = a1 - 2 * b1 + c1
            if den != 0 { f0 += 0.5 * (a1 - c1) / den * (freqs[1] - freqs[0]) }
        }
        let med = BM.median(band.map { power[$0] })
        let prom = med > 0 ? power[kmax] / med : Double.nan
        let df = freqs[1] - freqs[0]
        let pw = freqs.indices.filter { abs(freqs[$0] - freqs[kmax]) <= 1.0 }.map { power[$0] }.reduce(0, +) * df
        out.wobble_hz = fin(f0)
        out.wobble_prominence = fin(prom)
        out.wobble_rhythmic = !prom.isNaN && prom >= P.spiralProminence
        out.wobble_mm = fin(pw.squareRoot() * mmPerPt)
        return out
    }
}
