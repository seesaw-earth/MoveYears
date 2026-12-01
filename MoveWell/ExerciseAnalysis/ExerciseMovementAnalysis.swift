// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// A recorded exercise's video, analysed for its own exercise: the labels of its time (lead-in, each demonstration,
// tail) from the session's record, and the exercise's measures (ExerciseMeasureCatalog.swift) demonstration by
// demonstration from the 3D keypoints (ExerciseKinematics.swift). Foundation only; checked on Linux
// (Checks/linux/exercise_measures_main.swift).
//
// - The session wrote when the exercise ran in the file and how its demonstrations were timed (MovementWindow). The
//   person follows the figure a little late, so each demonstration's stretch of video is read a moment later
//   (`followLag`); the file's tail after the last demonstration takes that up.
// - The start position: the moment just before the exercise begins (the end of the start countdown; the person stands
//   still, hands down). The start-relative signals are zeroed there, and the trunk's lean and bend are read against
//   the trunk's frame there. Without tracked frames there, the beginning of the movement stands in; failing that, the
//   signal's own middle.
// - For each demonstration: how far the signal went to each side of the start (or how far each arm went). The video's
//   value is the median over its demonstrations, so one odd repetition does not decide it.
// - A value is given only where the person was tracked through enough of the demonstration, and a measure says "no
//   clear movement" rather than a small number when the swing is within the tracking's own jitter. The jitter is
//   estimated from the signal itself, frame to frame (ExerciseKinematics.jitter), so the bar rises when the tracking
//   is rough: a head 15 cm wide tracked to a few millimetres still wobbles by several degrees.
// - Signals are smoothed over a sixteenth of a demonstration (0.4 s at most): the peaks of a slow movement are read
//   from several frames, a quick one is not flattened.
// Nothing here judges the movement: there is no target, no "good" range and no comparison with the figure.

import Foundation

/// A stretch of a video's time and what it is.
struct ExerciseTimeLabel: Equatable, Hashable, Sendable {
    enum Kind: Equatable, Hashable, Sendable {
        /// Before the exercise begins (the start countdown, getting into position).
        case leadIn
        /// A demonstration of the exercise, by its number (from 1).
        case demonstration(Int)
        /// The exercise ran, but how its demonstrations were timed is not known (an earlier record).
        case movement
        /// After the last demonstration.
        case tail
    }
    var kind: Kind
    var start: Double
    var end: Double
}

/// One measure's signals over the video, for the review's curves.
struct ExerciseMeasureTrack: Sendable {
    var kind: ExerciseMeasureKind
    var times: [Double]
    /// One signal, read to both sides of the start position (positive: left, up or forward) — or the left arm's.
    var first: [Double]
    /// The right arm's (two-armed measures only).
    var second: [Double]?
}

struct ExerciseMovementAnalysis: Sendable {
    var summary: ExerciseMeasureSummary
    var tracks: [ExerciseMeasureTrack]
    var labels: [ExerciseTimeLabel]
}

enum ExerciseMovementAnalyzer {
    static let source = "instanthmr-3d"
    /// The person follows the figure about this late: each demonstration's stretch of video is read this much later.
    static let followLag = 0.4
    /// The start position is read from this long before the exercise begins to this long after.
    static let startBefore = 0.8
    static let startAfter = 0.2
    /// A demonstration needs this share of its frames tracked (and four frames at least) to give a value.
    static let minTrackedShare = 0.5
    /// A clear movement swings at least this many times the smoothed signal's jitter (and the measure's own floor).
    static let clearFactor = 6.0

    /// How long a window's signals are smoothed over: a sixteenth of one demonstration, 0.4 s at most (a movement that
    /// goes out and back once per demonstration loses about 1% of its peak; one of under a second is not smoothed at
    /// 15 frames a second).
    static func smoothSeconds(_ w: MovementWindow) -> Double {
        guard let cycle = w.cycleSeconds, let rate = w.rate, cycle > 0, rate > 0 else { return 0.2 }
        return min(0.4, max(0.05, cycle / rate / 16))
    }

    // MARK: the labels of a video's time

    /// Lead-in, each demonstration (or the movement as a whole), tail — in the file's time, in order, without gaps
    /// inside the exercise. `duration`: the file's length.
    static func labels(windows: [MovementWindow], duration: Double) -> [ExerciseTimeLabel] {
        var out: [ExerciseTimeLabel] = []
        var cursor = 0.0
        let sorted = windows.sorted { $0.start < $1.start }
        for (k, w) in sorted.enumerated() {
            let start = max(0, min(duration, w.start))
            let end = max(start, min(duration, w.end ?? duration))
            if start - cursor > 0.05 {
                out.append(ExerciseTimeLabel(kind: k == 0 ? .leadIn : .tail, start: cursor, end: start))
            }
            let spans = w.demonstrations(until: duration)
            if spans.isEmpty {
                if end - start > 0.05 { out.append(ExerciseTimeLabel(kind: .movement, start: start, end: end)) }
            } else {
                for s in spans where min(end, s.end) - max(start, s.start) > 0.05 {
                    out.append(ExerciseTimeLabel(kind: .demonstration(s.number), start: max(start, s.start), end: min(end, s.end)))
                }
            }
            cursor = end
        }
        if duration - cursor > 0.05, !sorted.isEmpty {
            out.append(ExerciseTimeLabel(kind: .tail, start: cursor, end: duration))
        }
        return out
    }

    // MARK: the measures

    /// The exercise's measures in a video. Nil when the exercise has none, the video has no labelled movement, or the
    /// person was not tracked in it.
    static func analyse(_ series: ExercisePoseSeries, exerciseID: String, windows: [MovementWindow], duration: Double,
                        kinds: [ExerciseMeasureKind]? = nil) -> ExerciseMovementAnalysis? {
        let kinds = kinds ?? ExerciseMeasureCatalog.measures(for: exerciseID)
        let moving = windows.filter { ($0.end ?? duration) - $0.start > 0.2 }.sorted { $0.start < $1.start }
        guard !kinds.isEmpty, !moving.isEmpty, series.count >= 4 else { return nil }
        let k = ExerciseKinematics(series)
        let times = series.times

        // How much of the movement was tracked.
        var inWindow = 0, tracked = 0
        var seconds = 0.0
        for w in moving {
            let end = min(duration, w.end ?? duration)
            seconds += max(0, end - w.start)
            for i in 0..<series.count where times[i] >= w.start && times[i] <= end {
                inWindow += 1
                if k.trunk[i] != nil { tracked += 1 }
            }
        }
        guard inWindow > 0, tracked >= 4 else { return nil }

        // The demonstrations' stretches of video, read a little late; without their timing, each window whole.
        struct Stretch { var number: Int; var from: Double; var to: Double; var window: Int }
        var stretches: [Stretch] = []
        for (n, w) in moving.enumerated() {
            let end = min(duration, w.end ?? duration)
            let spans = w.demonstrations(until: duration)
            if spans.isEmpty {
                stretches.append(Stretch(number: stretches.count + 1, from: w.start, to: min(duration, end + followLag), window: n))
            } else {
                for s in spans {
                    stretches.append(Stretch(number: s.number, from: min(duration, s.start + followLag),
                                             to: min(duration, s.end + followLag), window: n))
                }
            }
        }
        let starts: [StartFrame?] = moving.map { w in
            k.startFrame(from: w.start - startBefore, to: w.start + startAfter)
                ?? k.startFrame(from: w.start, to: w.start + 0.35)
                ?? k.startFrame(from: w.start, to: w.start + 0.6)
        }
        let interval = series.frameInterval ?? (1.0 / 15)

        var results: [ExerciseMeasureResult] = []
        var tracks: [ExerciseMeasureTrack] = []
        for kind in kinds {
            // One corrected signal (or two: the arms) per window, each zeroed at that window's start position.
            let channels = kind.twoSided ? [false, true] : [false]
            var perWindow: [[[Double]]] = []                   // window → channel → frames
            var noise: [Double] = []                            // the smoothed signals' jitter, per window and channel
            for (n, w) in moving.enumerated() {
                var signals: [[Double]] = []
                let smoothing = smoothSeconds(w)
                let width = Double(2 * ExerciseKinematics.smoothHalfWidth(interval: series.frameInterval, seconds: smoothing) + 1)
                for second in channels {
                    let raw = k.raw(kind, second: second, start: starts[n])
                    let end = min(duration, w.end ?? duration)
                    if let j = ExerciseKinematics.jitter(raw, times: times, from: w.start, to: end + followLag) {
                        noise.append(j / width.squareRoot())
                    }
                    var x = ExerciseKinematics.smooth(raw, times: times, interval: series.frameInterval, seconds: smoothing)
                    if Self.startRelative(kind) {
                        // The start position; else the exercise's first moment (the person follows the figure a
                        // little late, so it is usually still the start position); else the signal's own middle.
                        let zero = Self.level(x, times, from: w.start - startBefore, to: w.start + startAfter)
                            ?? Self.level(x, times, from: w.start, to: w.start + 0.35)
                            ?? Self.level(x, times, from: w.start, to: w.start + 0.6)
                            ?? Self.middle(x, times, from: w.start, to: end + followLag)
                        if let zero { x = x.map { $0 - zero } } else { x = x.map { _ in .nan } }
                    }
                    signals.append(x)
                }
                perWindow.append(signals)
            }
            // Each demonstration's two values.
            var each: [ExerciseMeasurePair] = []
            var swings: [Double] = []
            for s in stretches {
                let expected = max(4, Int(((s.to - s.from) / interval * minTrackedShare).rounded(.up)))
                var values: [Double?] = []
                var swing: Double?
                for x in perWindow[s.window] {
                    var lo = Double.infinity, hi = -Double.infinity, n = 0
                    for i in 0..<series.count where times[i] >= s.from && times[i] <= s.to && x[i].isFinite {
                        lo = min(lo, x[i]); hi = max(hi, x[i]); n += 1
                    }
                    guard n >= expected else { values.append(nil); continue }
                    swing = max(swing ?? 0, hi - lo)
                    if kind.twoSided {
                        values.append(Self.amount(kind, lo: lo, hi: hi))
                    } else {
                        values.append(max(0, hi))
                        values.append(max(0, -lo))
                    }
                }
                if kind.twoSided {
                    each.append(ExerciseMeasurePair(number: s.number, first: values.first ?? nil, second: values.count > 1 ? values[1] : nil))
                } else if values.count == 2 {
                    each.append(ExerciseMeasurePair(number: s.number, first: values[0], second: values[1]))
                } else {
                    each.append(ExerciseMeasurePair(number: s.number, first: nil, second: nil))
                }
                if let swing { swings.append(swing) }
            }
            let first = EV.median(each.compactMap(\.first)), second = EV.median(each.compactMap(\.second))
            let jitter = noise.max()
            let clear = (EV.median(swings) ?? 0) >= max(kind.floor, clearFactor * (jitter ?? 0))
            results.append(ExerciseMeasureResult(kind: kind, first: first.map(Self.round1), second: second.map(Self.round1),
                                                 each: each.map { ExerciseMeasurePair(number: $0.number, first: $0.first.map(Self.round1),
                                                                                      second: $0.second.map(Self.round1)) },
                                                 clear: clear, jitter: jitter.map(Self.round1)))
            // The review's curve: the first window's signals (a video holds one exercise block).
            let shown = perWindow[0]
            tracks.append(ExerciseMeasureTrack(kind: kind, times: times, first: shown[0], second: shown.count > 1 ? shown[1] : nil))
        }
        let summary = ExerciseMeasureSummary(exerciseID: exerciseID, measures: results,
                                             tracked: Double(tracked) / Double(inWindow),
                                             demonstrations: stretches.count, seconds: seconds, source: source)
        return ExerciseMovementAnalysis(summary: summary, tracks: tracks, labels: labels(windows: windows, duration: duration))
    }

    /// Signals reported as the change from the start position.
    static func startRelative(_ kind: ExerciseMeasureKind) -> Bool {
        switch kind {
        case .armRaise, .armBack, .elbowBend: return false
        default: return true
        }
    }

    /// An arm's value in one demonstration: the highest raise, draw-back or bend reached; the shoulder's whole turn;
    /// the shoulder's lift above its start.
    static func amount(_ kind: ExerciseMeasureKind, lo: Double, hi: Double) -> Double {
        switch kind {
        case .shoulderTurn: return hi - lo
        case .shoulderLift: return max(0, hi)
        default: return hi
        }
    }

    /// The signal's level over [from, to]: its median there, with three finite values at least.
    static func level(_ x: [Double], _ times: [Double], from: Double, to: Double) -> Double? {
        var values: [Double] = []
        for i in 0..<x.count where times[i] >= from && times[i] <= to && x[i].isFinite { values.append(x[i]) }
        return values.count >= 3 ? EV.median(values) : nil
    }

    /// Half-way between the signal's extremes over [from, to] (the last resort for the start position).
    static func middle(_ x: [Double], _ times: [Double], from: Double, to: Double) -> Double? {
        var lo = Double.infinity, hi = -Double.infinity, n = 0
        for i in 0..<x.count where times[i] >= from && times[i] <= to && x[i].isFinite { lo = min(lo, x[i]); hi = max(hi, x[i]); n += 1 }
        return n >= 3 ? (lo + hi) / 2 : nil
    }

    static func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }
}
