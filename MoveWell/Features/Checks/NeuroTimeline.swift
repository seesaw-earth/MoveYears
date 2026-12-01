// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The neurological tests by date: what each recording measured, the right and the left side next to each other, so a
// person and their doctor can read down the dates ("14 March: finger to nose, right 8 touches, left 7; closest 2 cm;
// wobble 4 mm; elbow 62° to 171°"). The numbers are the stored estimates (NeuroMeasures, NeuroTracks, TouchMeasures);
// this file only lays them out.
//
// Recorded for the doctor, never graded: a row says how many, how fast, how close, how regular — no "good", "poor",
// "normal" or "abnormal", no cut-off, no comparison with other people (MOVEWELL_SPEC §2.3). Rows that describe how the
// movement went rather than how much of it there was are marked `describes` and shown together.
// Foundation only; checked in Checks/linux/check_review_main.swift.

import Foundation

/// One measure of a recording, for the right and the left side (or, `both`, for the body as a whole).
struct NeuroMeasureRow: Identifiable, Equatable, Sendable {
    enum Unit: Equatable, Sendable { case count, seconds, cm, mm, percent, degrees, perSecond, shoulderPercent, palmPercent, shinPercent, ms }
    /// Stable across recordings ("finger_nose.touches"): the key of a trend.
    var id: String
    var title: String
    var unit: Unit
    var right: Double?
    var left: Double?
    var both: Double?
    /// A second number shown with the first ("62° to 171°"): the range's far end.
    var rightTo: Double?
    var leftTo: Double?
    /// How the movement went (accuracy, steadiness, rhythm, joint range, what was seen), as opposed to how much.
    var describes = false

    var hasValue: Bool { right != nil || left != nil || both != nil }

    func text(_ v: Double?, to: Double? = nil) -> String {
        guard let v else { return "—" }
        if let to { return tr("%1$@ to %2$@", NeuroMeasureRow.text(v, unit), NeuroMeasureRow.text(to, unit)) }
        return NeuroMeasureRow.text(v, unit)
    }

    static func text(_ v: Double, _ unit: Unit) -> String {
        switch unit {
        case .count: return L10n.number(v, digits: 0)
        case .seconds: return CheckCatalog.seconds(v)
        case .cm: return tr("%@ cm", L10n.number(v, digits: abs(v) < 10 ? 1 : 0))
        case .mm: return tr("%@ mm", L10n.number(v, digits: abs(v) < 10 ? 1 : 0))
        case .percent, .shoulderPercent, .palmPercent, .shinPercent: return L10n.percent(v / 100)
        case .degrees: return tr("%@°", L10n.number(v, digits: 0))
        case .perSecond: return tr("%@ a second", L10n.number(v, digits: 1))
        case .ms: return tr("%@ ms", L10n.number(v, digits: 0))
        }
    }
}

/// One recording of a neurological test, for the list by date.
struct NeuroTimelineEntry: Identifiable, Equatable, Sendable {
    var id: UUID
    var date: Date
    var kind: CheckKind
    var memoryID: UUID?
    /// The headline the test's tile shows ("≈ Right 8 touches · left 7 touches"), or nil.
    var headline: String?
    var rows: [NeuroMeasureRow]
    /// The video has not been analysed yet (or has no video).
    var pending: Bool
}

/// A row's values over the dates, oldest first: one point per day (the day's last recording).
struct NeuroTrendPoint: Identifiable, Equatable, Sendable {
    var id: UUID
    var date: Date
    var right: Double?
    var left: Double?
}

enum NeuroTimeline {
    /// The tests listed by date: the neurological ones and the tremor recording.
    static let kinds: [CheckKind] = [.armDrift, .handMoves, .footMoves, .tremor, .screenTap, .spiral, .tandemWalk, .heelToeWalk]

    static func entries(_ records: [CheckRecord], kind: CheckKind) -> [NeuroTimelineEntry] {
        records.filter { $0.kind == kind }.sorted { $0.date > $1.date }.map { r in
            let rows = rows(r)
            return NeuroTimelineEntry(id: r.id, date: r.date, kind: r.kind, memoryID: r.memoryID,
                                      headline: CheckCatalog.value(r) ?? CheckCatalog.videoValue(r), rows: rows,
                                      pending: rows.isEmpty && r.timed?.unable != true)
        }
    }

    /// The kinds that have a recording, in the list's order.
    static func kinds(in records: [CheckRecord]) -> [CheckKind] {
        let have = Set(records.map(\.kind))
        return kinds.filter(have.contains)
    }

    /// The rows worth a trend line: those with a value on two days or more.
    static func trendRows(_ entries: [NeuroTimelineEntry]) -> [NeuroMeasureRow] {
        var seen: [String: NeuroMeasureRow] = [:], order: [String] = []
        for e in entries {
            for r in e.rows where r.hasValue {
                if seen[r.id] == nil { seen[r.id] = r; order.append(r.id) }
            }
        }
        return order.compactMap { seen[$0] }.filter { trend(entries, row: $0.id).count >= 2 }
    }

    static func trend(_ entries: [NeuroTimelineEntry], row id: String, calendar: Calendar = .current) -> [NeuroTrendPoint] {
        var byDay: [Date: NeuroTrendPoint] = [:]
        // Oldest first, so a later recording of the same day replaces an earlier one.
        for e in entries.sorted(by: { $0.date < $1.date }) {
            guard let r = e.rows.first(where: { $0.id == id }), r.hasValue else { continue }
            let day = calendar.startOfDay(for: e.date)
            byDay[day] = NeuroTrendPoint(id: e.id, date: e.date, right: r.right ?? r.both, left: r.left)
        }
        return byDay.values.sorted { $0.date < $1.date }
    }

    // MARK: a recording's rows

    static func rows(_ r: CheckRecord) -> [NeuroMeasureRow] {
        var out: [NeuroMeasureRow] = []
        func add(_ id: String, _ title: String, _ unit: NeuroMeasureRow.Unit, right: Double? = nil, left: Double? = nil, both: Double? = nil,
                 rightTo: Double? = nil, leftTo: Double? = nil, describes: Bool = false) {
            let row = NeuroMeasureRow(id: id, title: title, unit: unit, right: right, left: left, both: both, rightTo: rightTo, leftTo: leftTo,
                                      describes: describes)
            if row.hasValue { out.append(row) }
        }
        switch r.kind {
        case .armDrift:
            guard let a = r.video?.armExam else { break }
            let fr = a.finger_nose["right"], fl = a.finger_nose["left"]
            let xr = r.video?.neuro?.finger_nose["right"], xl = r.video?.neuro?.finger_nose["left"]
            add("finger_nose.touches", tr("Finger to nose: touches in 10 s"), .count, right: fr?.touches.map(Double.init), left: fl?.touches.map(Double.init))
            add("finger_nose.time", tr("Time for one touch"), .seconds, right: fr?.time_per_touch_s, left: fl?.time_per_touch_s)
            if fr?.closest_cm != nil || fl?.closest_cm != nil {
                add("finger_nose.closest", tr("Closest to the nose"), .cm, right: fr?.closest_cm, left: fl?.closest_cm, describes: true)
            } else {
                add("finger_nose.closest_pct", tr("Closest to the nose (of a shoulder width)"), .shoulderPercent, right: fr?.closest_pct, left: fl?.closest_pct,
                    describes: true)
            }
            if fr?.jitter_mm != nil || fl?.jitter_mm != nil {
                add("finger_nose.wobble", tr("Wobble near the nose"), .mm, right: fr?.jitter_mm, left: fl?.jitter_mm, describes: true)
            } else {
                add("finger_nose.wobble_pct", tr("Wobble near the nose (of a shoulder width)"), .shoulderPercent, right: fr?.jitter_pct, left: fl?.jitter_pct,
                    describes: true)
            }
            add("finger_nose.rhythm", tr("Rhythm variation"), .percent, right: xr?.interval_cv.map { $0 * 100 }, left: xl?.interval_cv.map { $0 * 100 },
                describes: true)
            add("finger_nose.elbow", tr("Elbow, most bent to straightest"), .degrees, right: xr?.elbow_min_deg, left: xl?.elbow_min_deg,
                rightTo: xr?.elbow_max_deg, leftTo: xl?.elbow_max_deg, describes: true)
            add("finger_nose.seen", tr("Seen by the camera"), .percent, right: xr?.seen.map { $0 * 100 }, left: xl?.seen.map { $0 * 100 }, describes: true)
            let dr = a.drift["right"], dl = a.drift["left"]
            if dr?.drop_cm != nil || dl?.drop_cm != nil {
                add("drift.drop", tr("Arms held out: sank (−: rose)"), .cm, right: dr?.drop_cm, left: dl?.drop_cm)
            } else {
                add("drift.drop_pct", tr("Arms held out: sank, of a shoulder width (−: rose)"), .shoulderPercent, right: dr?.drop_pct, left: dl?.drop_pct)
            }
            add("drift.palm", tr("Palm turned down (−: up)"), .degrees, right: dr?.pronation_deg, left: dl?.pronation_deg, describes: true)
        case .handMoves, .footMoves:
            guard let e = r.kind == .handMoves ? r.video?.hands : r.video?.feet else { break }
            for task in ["finger_tap", "open_close", "pron_sup", "toe_tap", "leg_agility"] {
                let rs = e.tasks.first { $0.task == task && $0.side == "right" }, ls = e.tasks.first { $0.task == task && $0.side == "left" }
                guard rs != nil || ls != nil else { continue }
                let name = CheckCatalog.taskShort(task)
                add(task + ".count", tr("%@: movements in 10 s", name), .count, right: rs?.count.map(Double.init), left: ls?.count.map(Double.init))
                add(task + ".rate", tr("%@: speed", name), .perSecond, right: rs?.rate_hz, left: ls?.rate_hz)
                let unit: NeuroMeasureRow.Unit
                switch rs?.unit ?? ls?.unit ?? "" {
                case "deg": unit = .degrees
                case "cm": unit = .cm
                case "pct_palm": unit = .palmPercent
                default: unit = .shinPercent
                }
                add(task + ".size", tr("%@: size", name), unit, right: rs?.size, left: ls?.size, describes: true)
                add(task + ".fade", tr("%@: size at the end against the start", name), .percent, right: rs?.size_change_pct, left: ls?.size_change_pct,
                    describes: true)
                add(task + ".rhythm", tr("%@: rhythm variation", name), .percent, right: rs?.interval_cv.map { $0 * 100 }, left: ls?.interval_cv.map { $0 * 100 },
                    describes: true)
                add(task + ".pauses", tr("%@: pauses", name), .count, right: rs?.hesitations.map(Double.init), left: ls?.hesitations.map(Double.init),
                    describes: true)
            }
        case .tremor:
            guard let t = r.video?.tremor else { break }
            let hz = { (side: String) -> Double? in t.sides[side].flatMap { $0.rhythmic == true ? $0.frequency_hz : nil } }
            add("tremor.hz", tr("Regular shake, times a second"), .perSecond, right: hz("right"), left: hz("left"), describes: true)
        case .screenTap:
            guard let taps = r.touch?.taps else { break }
            let rt = taps["right"], lt = taps["left"]
            add("tap.count", tr("Taps in 30 seconds"), .count, right: rt?.taps.map(Double.init), left: lt?.taps.map(Double.init))
            add("tap.hits", tr("On target"), .count, right: rt?.hits.map(Double.init), left: lt?.hits.map(Double.init), describes: true)
            add("tap.interval", tr("Time between taps"), .ms, right: rt?.interval_ms, left: lt?.interval_ms)
            add("tap.rhythm", tr("Rhythm variation"), .percent, right: rt?.interval_cv.map { $0 * 100 }, left: lt?.interval_cv.map { $0 * 100 }, describes: true)
            add("tap.error", tr("Distance from the centre"), .mm, right: rt?.error_mm, left: lt?.error_mm, describes: true)
        case .spiral:
            guard let sp = r.touch?.spirals else { break }
            let rs = sp["right"], ls = sp["left"]
            add("spiral.time", tr("Time"), .seconds, right: rs?.duration_s, left: ls?.duration_s)
            add("spiral.error", tr("Distance from the line"), .mm, right: rs?.error_mm, left: ls?.error_mm, describes: true)
            add("spiral.lifts", tr("Finger lifted"), .count, right: rs?.lifts.map(Double.init), left: ls?.lifts.map(Double.init), describes: true)
        case .tandemWalk:
            add("tandem.steps", tr("Correct heel-to-toe steps"), .count, both: r.timed?.tandemSteps.map(Double.init))
            add("tandem.time", tr("Time"), .seconds, both: r.timed?.seconds)
        case .heelToeWalk:
            add("toes.steps", tr("Steps on the toes"), .count, both: r.timed?.toeSteps.map(Double.init))
            add("heels.steps", tr("Steps on the heels"), .count, both: r.timed?.heelSteps.map(Double.init))
        default:
            break
        }
        return out
    }
}
