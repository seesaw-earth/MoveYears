// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The review of a neurological test's video and of a video that shows only the upper body (Checks/linux/run.sh):
// the labels of a test video's time, the curves and the measures beyond the reference (the elbow's range, the rhythm,
// what was seen) on a synthetic arm doing finger-to-nose with known angles, the curves of the repeated hand and foot
// movements on a synthetic hand and leg (one dot for every movement the measure counts), the list by date, what the camera saw of
// the body from 2D keypoints, the digest that reports nothing about legs it did not see, and the figure drawn seated.
import Foundation

private var passed = 0
private func check(_ ok: @autoclosure () -> Bool, _ what: String, line: UInt = #line) {
    guard ok() else { print("✗ \(what) (line \(line))"); exit(1) }
    passed += 1
    print("✓ \(what)")
}
private func near(_ a: Double?, _ b: Double, _ tolerance: Double) -> Bool { a.map { abs($0 - b) <= tolerance } ?? false }

// MARK: a synthetic arm

/// A seated person facing the camera (x to the picture's right, y down, z away; metres), the right arm going from
/// stretched out to the side to the nose and back `rate` times a second in [start, start + length]; the fingertip is
/// missing in `hidden` (a share of the window's frames, in one run). `wobble`: the touches' rhythm is uneven.
private func fingerNoseSeries(rate: Double = 0.8, start: Double = 2, length: Double = 10, fps: Double = 30, hidden: Double = 0,
                              wobble: Bool = false, is3D: Bool = true) -> BodySeries {
    let upper = 0.30, fore = 0.26, hand = 0.17
    let ls = Vec3(0.19, 0, 3), rs = Vec3(-0.19, 0, 3), nose = Vec3(0, -0.22, 2.92)
    let out = rs + Vec3(-(upper + fore + hand) * 0.985, 0, 0)        // nearly straight, to the side
    let touch = nose + Vec3(-0.01, 0.01, -0.01)
    var times: [Double] = [], xyz: [[Vec3]] = []
    let n = Int((start + length + 2) * fps)
    for i in 0..<n {
        let t = Double(i) / fps
        var phase = 0.0
        if t >= start, t <= start + length {
            var u = (t - start) * rate
            if wobble { u += 0.18 * sin(2 * .pi * 0.23 * (t - start)) }
            phase = 0.5 - 0.5 * cos(2 * .pi * u)
        }
        let tip = out + (touch - out) * phase
        // Two links (the upper arm; the forearm with the hand): the elbow below the line from shoulder to fingertip.
        let d = tip - rs, dist = BM.norm(d), a = upper, b = fore + hand
        let along = (a * a - b * b + dist * dist) / (2 * dist)
        let h = max(0, a * a - along * along).squareRoot()
        let axis = BM.unit(d)
        var down = Vec3(0, 1, 0) - axis * BM.dot(Vec3(0, 1, 0), axis)
        down = BM.norm(down) > 1e-6 ? BM.unit(down) : Vec3(0, 0, -1)
        let elbow = rs + axis * along + down * h
        let wrist = elbow + BM.unit(tip - elbow) * fore
        var row = [Vec3](repeating: BM.nanVec, count: AJ.count)
        row[AJ.nose.rawValue] = nose
        row[AJ.lShoulder.rawValue] = ls
        row[AJ.rShoulder.rawValue] = rs
        row[AJ.rElbow.rawValue] = elbow
        row[AJ.rWrist.rawValue] = wrist
        row[AJ.lElbow.rawValue] = ls + Vec3(0.02, 0.29, 0)
        row[AJ.lWrist.rawValue] = ls + Vec3(0.03, 0.54, -0.05)
        let inHidden = hidden > 0 && t >= start + 1 && t < start + 1 + hidden * length
        if !inHidden { row[AJ.rIndexTip.rawValue] = tip }
        if !is3D { row = row.map { BM.finite($0) ? Vec3($0.x, $0.y, 0) : $0 } }
        times.append(t)
        xyz.append(row)
    }
    return BodySeries(times: times, xyz: xyz, is3D: is3D, metric: is3D, source: "synthetic")
}

/// The elbow's angle of the synthetic arm at its most bent and its straightest (law of cosines on the two links, over
/// the fingertip's straight path: the hand passes closer to the shoulder on its way than it ends).
private func elbowLimits() -> (Double, Double) {
    let a = 0.30, b = 0.43
    func angle(_ d: Double) -> Double { acos(min(1, max(-1, (a * a + b * b - d * d) / (2 * a * b)))) * 180 / .pi }
    let rs = Vec3(-0.19, 0, 3), touch = Vec3(-0.01, -0.21, 2.91), out = rs + Vec3(-0.73 * 0.985, 0, 0)
    let d = (0...1000).map { BM.norm(out + (touch - out) * (Double($0) / 1000) - rs) }
    return (angle(d.min()!), angle(d.max()!))
}

// MARK: a synthetic hand and a synthetic leg

/// The right hand in front of the camera (frame heights; palm 0.1 long), doing one hand task `rate` times a second in
/// [start, start + length]: finger tapping (thumb to index tip from 10 % to 90 % of the palm), opening and closing
/// (the four fingertips from 80 % to 180 % of the palm from the wrist), or turning (the knuckle line ±60°). The left
/// hand is not in the picture. `hidden`: the hand is missing for that share of the window, in one run.
private func handSeries(task: String, rate: Double = 3, start: Double = 2, length: Double = 10, fps: Double = 60, hidden: Double = 0) -> HandSeries {
    let none = Vec2(.nan, .nan), palm = 0.1
    let wrist = Vec2(0.5, 0.6), knuckle = Vec2(0.5, 0.5), thumb = Vec2(0.44, 0.47)
    var times: [Double] = [], pts: [[[Vec2]]] = []
    for i in 0..<Int((start + length + 2) * fps) {
        let t = Double(i) / fps
        let moving = t >= start && t <= start + length
        let phase = moving ? 0.5 - 0.5 * cos(2 * .pi * rate * (t - start)) : 0
        var hand = [Vec2](repeating: none, count: HJ.count)
        hand[HJ.wrist.rawValue] = wrist
        hand[HJ.middleMCP.rawValue] = knuckle
        hand[HJ.thumbTip.rawValue] = thumb
        switch task {
        case "finger_tap":
            hand[HJ.indexTip.rawValue] = Vec2(thumb.x + palm * (0.1 + 0.8 * phase), thumb.y)
        case "open_close":
            let reach = palm * (0.8 + 1.0 * phase)
            for (k, tip) in [HJ.indexTip, .middleTip, .ringTip, .littleTip].enumerated() {
                let a = (Double(k) - 1.5) * 0.12
                hand[tip.rawValue] = Vec2(wrist.x + reach * sin(a), wrist.y - reach * cos(a))
            }
        default:
            let turn = (moving ? 60 * sin(2 * .pi * rate * (t - start)) : 0) * .pi / 180
            hand[HJ.indexMCP.rawValue] = Vec2(knuckle.x + 0.04 * cos(turn), knuckle.y + 0.04 * sin(turn))
            hand[HJ.littleMCP.rawValue] = Vec2(knuckle.x - 0.04 * cos(turn), knuckle.y - 0.04 * sin(turn))
        }
        if hidden > 0, t >= start + 1, t < start + 1 + hidden * length { hand = [Vec2](repeating: none, count: HJ.count) }
        times.append(t)
        pts.append([[Vec2](repeating: none, count: HJ.count), hand])
    }
    return HandSeries(times: times, pts: pts)
}

/// A seated person facing the camera (y down; metres), doing a foot task with the right foot `rate` times a second
/// in [start, start + length]: leg lifts (the foot raised 10 cm and put down) or toe tapping (the toes raised 5 cm,
/// the heel down).
private func footSeries(task: String, rate: Double = 1.5, start: Double = 2, length: Double = 10, fps: Double = 30, is3D: Bool = true) -> BodySeries {
    var times: [Double] = [], xyz: [[Vec3]] = []
    for i in 0..<Int((start + length + 2) * fps) {
        let t = Double(i) / fps
        let phase = t >= start && t <= start + length ? 0.5 - 0.5 * cos(2 * .pi * rate * (t - start)) : 0
        let lift = task == "leg_agility" ? 0.10 * phase : 0, toes = task == "toe_tap" ? 0.05 * phase : 0
        var row = [Vec3](repeating: BM.nanVec, count: AJ.count)
        row[AJ.nose.rawValue] = Vec3(0, 0.18, 2.95)
        row[AJ.lShoulder.rawValue] = Vec3(0.19, 0.40, 3)
        row[AJ.rShoulder.rawValue] = Vec3(-0.19, 0.40, 3)
        row[AJ.lHip.rawValue] = Vec3(0.10, 0.90, 3)
        row[AJ.rHip.rawValue] = Vec3(-0.10, 0.90, 3)
        row[AJ.lKnee.rawValue] = Vec3(0.10, 0.90, 2.6)
        row[AJ.rKnee.rawValue] = Vec3(-0.10, 0.90 - lift, 2.6)
        row[AJ.lAnkle.rawValue] = Vec3(0.10, 1.30, 2.6)
        row[AJ.rAnkle.rawValue] = Vec3(-0.10, 1.30 - lift, 2.6)
        row[AJ.lHeel.rawValue] = Vec3(0.10, 1.35, 2.62)
        row[AJ.rHeel.rawValue] = Vec3(-0.10, 1.35 - lift, 2.62)
        row[AJ.lToe.rawValue] = Vec3(0.10, 1.35, 2.45)
        row[AJ.rToe.rawValue] = Vec3(-0.10, 1.35 - lift - toes, 2.45)
        if !is3D { row = row.map { BM.finite($0) ? Vec3($0.x, $0.y, 0) : $0 } }
        times.append(t)
        xyz.append(row)
    }
    return BodySeries(times: times, xyz: xyz, is3D: is3D, metric: is3D, source: "synthetic")
}

@main struct CheckReviewHarness {
    static func main() {
        labels()
        tracksAndExtras()
        repeatedMovements()
        timeline()
        coverage()
        seated()
        arrangement()
        print("check review: \(passed) checks passed")
    }

    // MARK: the video's time, labelled

    static func labels() {
        let segments = [TaskWindow(task: "drift", side: "both", start: 12, planned: 20),
                        TaskWindow(task: "finger_nose", side: "right", start: 48, planned: 10),
                        TaskWindow(task: "finger_nose", side: "left", start: 75, planned: 10)]
        let plain = NeuroTracks.labels(segments: segments, cues: nil, duration: 90)
        check(plain.map(\.kind) == [.between, .part, .between, .part, .between, .part, .between], "without cues: the parts and what lies between them")
        check(plain.first?.start == 0 && plain.last?.end == 90 && zip(plain, plain.dropFirst()).allSatisfy { $0.end == $1.start },
              "the labels cover the whole video without a gap or an overlap")
        check(plain[1].start == 12 && plain[1].end == 32 && plain[1].task == "drift" && plain[3].side == "right" && plain[5].index == 2,
              "a part runs from its start cue for its planned length, and knows which window it is")
        let cues = [CheckCue(t: 1.5, kind: "say", part: 0), CheckCue(t: 12, kind: "go", part: 0), CheckCue(t: 32, kind: "stop", part: 0),
                    CheckCue(t: 34.2, kind: "say", part: 1), CheckCue(t: 48, kind: "go", part: 1), CheckCue(t: 58, kind: "stop", part: 1),
                    CheckCue(t: 60.1, kind: "say", part: 2), CheckCue(t: 75, kind: "go", part: 2), CheckCue(t: 85, kind: "stop", part: 2)]
        let said = NeuroTracks.labels(segments: segments, cues: cues, duration: 90)
        check(said.map(\.kind) == [.between, .instruction, .part, .between, .instruction, .part, .between, .instruction, .part, .between],
              "with cues: each part is preceded by its instruction")
        check(said[1].start == 1.5 && said[1].end == 12 && said[4].start == 34.2 && said[4].end == 48 && said[4].side == "right",
              "an instruction runs from the moment the app began it to the start cue, and belongs to its part")
        check(zip(said, said.dropFirst()).allSatisfy { $0.end == $1.start } && said.last?.end == 90, "…still without gaps")
        let short = NeuroTracks.labels(segments: segments, cues: cues, duration: 52)
        check(short.last?.kind == .part && short.last?.end == 52 && short.count == 6, "a recording stopped in a part: the part ends with the video, nothing after it")
        check(NeuroTracks.labels(segments: [], cues: nil, duration: 30) == [CheckTimeLabel(kind: .between, index: -1, task: "", side: nil, start: 0, end: 30)],
              "no timed part: one quiet label")
        let shuffled = NeuroTracks.labels(segments: [segments[2], segments[0], segments[1]], cues: nil, duration: 90)
        check(shuffled.filter { $0.kind == .part }.map(\.index) == [1, 2, 0] && shuffled.filter { $0.kind == .part }.map(\.start) == [12, 48, 75],
              "windows out of order are laid out by time and keep their own place")
    }

    // MARK: curves, and the measures beyond the reference

    static func tracksAndExtras() {
        let window = [TaskWindow(task: "finger_nose", side: "right", start: 2, planned: 10)]
        let s = fingerNoseSeries()
        let reference = NeuroMeasures.armExam(s, segments: window)
        check(reference.finger_nose["right"]?.touches == 8, "the reference counts the synthetic arm's eight touches")
        let tracks = NeuroTracks.tracks(s, segments: window)
        check(tracks.count == 1 && tracks[0].lines.map(\.key) == ["nose_distance", "elbow"] && tracks[0].lines.map(\.unit) == ["cm", "deg"],
              "finger to nose: a curve of the fingertip's distance from the nose (cm) and one of the elbow's angle")
        check(tracks[0].marks.count == 8 && tracks[0].marks.allSatisfy { $0 > 2 && $0 < 12 },
              "the curve marks the same touches the reference counted")
        let expected = (0..<8).map { 2 + (Double($0) + 0.5) / 0.8 }
        check(zip(tracks[0].marks, expected).allSatisfy { abs($0 - $1) < 0.08 }, "…at the moments the fingertip reached the nose")
        let distance = tracks[0].lines[0].values.filter { $0.isFinite }
        check(near(distance.min(), 1.7, 1.5) && near(distance.max(), 94, 4), "the distance runs from about 2 cm at the nose to 94 cm with the arm stretched out")
        let (bent, straight) = elbowLimits()
        let elbow = tracks[0].lines[1].values.filter { $0.isFinite }
        check(near(elbow.min(), bent, 4) && near(elbow.max(), straight, 4),
              "the elbow's curve runs between the arm's known angles (\(Int(bent))° bent, \(Int(straight))° straight)")
        check(tracks[0].seen == 1 && tracks[0].times.first.map { $0 >= 2 } == true && tracks[0].times.last.map { $0 <= 12 } == true,
              "the curve covers the part's own time, all of it seen")
        let x = NeuroTracks.extras(s, segments: window)?.finger_nose["right"]
        check(near(x?.elbow_min_deg, bent, 9) && near(x?.elbow_max_deg, straight, 5) && (x?.elbowRange ?? 0) > 100,
              "the elbow's range is kept: most bent \(Int(x?.elbow_min_deg ?? 0))°, straightest \(Int(x?.elbow_max_deg ?? 0))° (2nd and 98th percentile)")
        check((x?.interval_cv ?? 1) < 0.03 && x?.seen == 1, "an even rhythm reads as almost no variation; everything was seen")
        let uneven = NeuroTracks.extras(fingerNoseSeries(wobble: true), segments: window)?.finger_nose["right"]
        check((uneven?.interval_cv ?? 0) > 0.08, "an uneven rhythm reads as variation (\(String(format: "%.2f", uneven?.interval_cv ?? 0)))")
        let partly = NeuroTracks.extras(fingerNoseSeries(hidden: 0.3), segments: window)?.finger_nose["right"]
        check(near(partly?.seen, 0.7, 0.03), "the fingertip out of the picture for three seconds of ten: seen 70 %")
        let flat = fingerNoseSeries(is3D: false)
        let x2 = NeuroTracks.extras(flat, segments: window)?.finger_nose["right"]
        check(x2 != nil && x2?.elbow_min_deg == nil && x2?.elbow_max_deg == nil && x2?.seen == 1,
              "a 2D track: no elbow range (a 2D angle depends on where the camera stood); the rest is kept")
        let flatTrack = NeuroTracks.tracks(flat, segments: window)
        check(flatTrack.first?.lines.first?.unit == "pct", "…and its distance is in shoulder widths")
        check(NeuroTracks.extras(s, segments: [TaskWindow(task: "drift", side: "both", start: 2, planned: 10)]) == nil
              && NeuroTracks.tracks(s, segments: [TaskWindow(task: "toe_tap", side: "right", start: 2, planned: 10)]).isEmpty,
              "no finger-to-nose part: no extras; a part without a curve: none drawn")
        // Arms held out: each wrist's height against where it was at the start of the hold.
        var held = fingerNoseSeries(rate: 0)
        for i in 0..<held.count {
            let t = held.times[i]
            let sag = t > 5 ? min(0.06, (t - 5) * 0.01) : 0
            held.xyz[i][AJ.rWrist.rawValue] = held.xyz[i][AJ.rShoulder.rawValue] + Vec3(0, 0.02 + sag, -0.55)
            held.xyz[i][AJ.lWrist.rawValue] = held.xyz[i][AJ.lShoulder.rawValue] + Vec3(0, 0.02, -0.55)
        }
        let drift = NeuroTracks.tracks(held, segments: [TaskWindow(task: "drift", side: "both", start: 2, planned: 20)])
        let right = drift.first?.lines.first { $0.key == "wrist_right" }?.values.filter { $0.isFinite } ?? []
        let left = drift.first?.lines.first { $0.key == "wrist_left" }?.values.filter { $0.isFinite } ?? []
        check(drift.count == 1 && near(right.last, -6, 0.6) && near(left.last, 0, 0.3) && near(right.first, 0, 0.3),
              "arms held out: the right wrist's curve sinks 6 cm, the left one stays level")
    }

    // MARK: the list by date

    static func timeline() {
        let cal = Calendar(identifier: .gregorian)
        func day(_ d: Int, _ hour: Int = 10) -> Date { cal.date(from: DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2026, month: 3, day: d, hour: hour))! }
        func record(_ date: Date, right: Int, left: Int, extras: Bool = true) -> CheckRecord {
            var exam = ArmExamEstimate()
            exam.finger_nose["right"] = FingerNoseSide(point: "index", touches: right, time_per_touch_s: 1.2, closest_cm: 2.1, jitter_mm: 4)
            exam.finger_nose["left"] = FingerNoseSide(point: "index", touches: left, time_per_touch_s: 1.4, closest_cm: 3.4, jitter_mm: 7)
            exam.drift["right"] = DriftSide(drop_pct: 4, drop_cm: 1.5, pronation_deg: 6)
            exam.drift["left"] = DriftSide(drop_pct: 1, drop_cm: 0.4, pronation_deg: -2)
            var v = VideoEstimates(engine: "instanthmr")
            v.armExam = exam
            if extras {
                v.neuro = NeuroExtras(finger_nose: ["right": ArmMovementExtra(elbow_min_deg: 62, elbow_max_deg: 171, interval_cv: 0.08, seen: 0.97),
                                                    "left": ArmMovementExtra(elbow_min_deg: 70, elbow_max_deg: 168, interval_cv: 0.21, seen: 0.9)])
            }
            return CheckRecord(date: date, kind: .armDrift, memoryID: UUID(), video: v)
        }
        let r = record(day(14), right: 8, left: 7)
        let rows = NeuroTimeline.rows(r)
        check(rows.map(\.id) == ["finger_nose.touches", "finger_nose.time", "finger_nose.closest", "finger_nose.wobble", "finger_nose.rhythm",
                                 "finger_nose.elbow", "finger_nose.seen", "drift.drop", "drift.palm"], "an arm test's rows, in reading order")
        check(rows[0].right == 8 && rows[0].left == 7 && !rows[0].describes && rows[0].text(rows[0].right) == "8",
              "touches: right 8, left 7 — a count, not a description")
        check(rows.filter(\.describes).map(\.id) == ["finger_nose.closest", "finger_nose.wobble", "finger_nose.rhythm", "finger_nose.elbow", "finger_nose.seen", "drift.palm"],
              "how close, how steady, how regular, the elbow's range and what was seen are marked as describing the movement")
        let elbow = rows.first { $0.id == "finger_nose.elbow" }!
        check(elbow.text(elbow.right, to: elbow.rightTo) == "62° to 171°" && elbow.text(elbow.left, to: elbow.leftTo) == "70° to 168°",
              "the elbow: most bent to straightest, each side")
        check(rows.first { $0.id == "finger_nose.rhythm" }?.right == 8 && rows.first { $0.id == "finger_nose.seen" }?.left == 90, "shares are shown as percentages")
        check(CheckCatalog.videoValue(r) == "≈ Right 8 touches · left 7 touches" && CheckCatalog.value(r) == nil,
              "the test's tile and history say what the video counted, marked as an estimate")
        let older = NeuroTimeline.rows(record(day(2), right: 6, left: 6, extras: false))
        check(!older.contains { $0.id == "finger_nose.elbow" } && older.contains { $0.id == "finger_nose.touches" }, "a recording from before the extras: its rows without them")
        var none = CheckRecord(date: day(20), kind: .armDrift, memoryID: UUID())
        check(NeuroTimeline.rows(none).isEmpty && CheckCatalog.videoValue(none) == nil, "not analysed yet: no rows, no headline")
        none.video = VideoEstimates(engine: "instanthmr")
        none.video?.armExam = ArmExamEstimate()
        check(NeuroTimeline.rows(none).isEmpty, "analysed, nothing measured: no rows (the panel says so in words)")
        let records = [record(day(14, 9), right: 5, left: 5), r, record(day(2), right: 6, left: 6, extras: false), record(day(9), right: 7, left: 8), none,
                       CheckRecord(date: day(10), kind: .walk4m, timed: TimedResult(seconds: 5))]
        let entries = NeuroTimeline.entries(records, kind: .armDrift)
        check(entries.map(\.date) == [day(20), day(14), day(14, 9), day(9), day(2)] && entries[0].pending && !entries[1].pending,
              "the recordings of one test, newest first; one without numbers is marked")
        check(entries[1].headline == "≈ Right 8 touches · left 7 touches", "each entry carries the tile's headline")
        check(NeuroTimeline.kinds(in: records) == [.armDrift], "only the neurological tests are listed")
        let trend = NeuroTimeline.trend(entries, row: "finger_nose.touches", calendar: cal)
        check(trend.map(\.right) == [6, 7, 8] && trend.map(\.left) == [6, 8, 7], "a row over the dates: one point a day, the day's last recording, oldest first")
        let trendable = NeuroTimeline.trendRows(entries).map(\.id)
        check(trendable.contains("finger_nose.touches") && trendable.contains("finger_nose.elbow"), "rows with values on two days can be charted")
        check(NeuroTimeline.trendRows([entries[1]]).isEmpty, "one day: no line yet")
        // Hand movements: the first task counted leads; each task has its rows.
        var hands = MovementTasksEstimate(measure: "hand_moves")
        hands.tasks = [CycleStats(count: 31, rate_hz: 3.2, size: 82, size_change_pct: -12, interval_cv: 0.09, hesitations: 1, task: "finger_tap", side: "right", unit: "pct_palm"),
                       CycleStats(count: 28, rate_hz: 2.9, size: 75, size_change_pct: -30, interval_cv: 0.14, hesitations: 0, task: "finger_tap", side: "left", unit: "pct_palm"),
                       CycleStats(count: 12, rate_hz: 1.3, size: 150, task: "pron_sup", side: "right", unit: "deg")]
        var hv = VideoEstimates(engine: "apple-vision-hand-pose")
        hv.hands = hands
        let h = CheckRecord(date: day(14), kind: .handMoves, memoryID: UUID(), video: hv)
        check(CheckCatalog.videoValue(h) == "≈ Finger tapping: Right 31 movements · left 28 movements", "hand movements: the finger tapping's counts lead")
        let hr = NeuroTimeline.rows(h)
        check(hr.first { $0.id == "finger_tap.count" }?.left == 28 && hr.first { $0.id == "finger_tap.fade" }?.left == -30
              && hr.first { $0.id == "pron_sup.size" }?.unit == .degrees && hr.first { $0.id == "pron_sup.size" }?.left == nil,
              "…with each movement's count, speed, size, fade and rhythm; a side that was not done stays empty")
        let tandem = CheckRecord(date: day(14), kind: .tandemWalk, timed: TimedResult(seconds: 14.2, tandemSteps: 9))
        check(NeuroTimeline.rows(tandem).map(\.both) == [9, 14.2], "the heel-to-toe walk: the helper's count and time, for the body as a whole")
    }

    // MARK: what the camera saw

    static func coverage() {
        func track(legsIn share: Double, frames: Int = 100, people: Bool = true) -> PoseTrack {
            var t = PoseTrack(header: PoseTrackHeader(poseEstimator: "test", processing: "raw", durationSeconds: Double(frames) / 15))
            for i in 0..<frames {
                var joints = (0..<MJ.count).flatMap { _ in [Float.nan, .nan, 0] }
                func set(_ j: Int, _ c: Float) { joints[j * 3] = 0.5; joints[j * 3 + 1] = 0.5; joints[j * 3 + 2] = c }
                if people {
                    for j in [MJ.nose, MJ.leftShoulder, MJ.rightShoulder, MJ.leftElbow, MJ.rightElbow, MJ.leftWrist, MJ.rightWrist] { set(j, 0.9) }
                    set(MJ.leftHip, 0.5)
                    // The legs: seen in the first `share` of the frames; later a knee alone, faintly.
                    if Double(i) < share * Double(frames) {
                        for j in [MJ.leftKnee, MJ.leftAnkle] { set(j, 0.8) }
                    } else {
                        set(MJ.rightKnee, 0.2)
                    }
                }
                t.append(time: Double(i) / 15, frameIndex: Int32(i), lightOK: true, joints: joints)
            }
            return t
        }
        let table = BodyCoverage.of(track: track(legsIn: 0.1))
        check(table.frames == 100 && near(table.legs, 0.1, 0.001) && !table.legsSeen && table.hipsSeen,
              "the legs in a tenth of the frames: not in the picture (the hips were)")
        check(BodyCoverage.of(track: track(legsIn: 0.3)).legsSeen && BodyCoverage.of(track: track(legsIn: 1)).legs == 1,
              "the legs in a third of the frames, or all: in the picture")
        check(BodyCoverage.of(track: track(legsIn: 0, people: false)).legsSeen, "nobody tracked: nothing is hidden on a guess")
        // The digest of a video without the legs reports nothing about them.
        let n = 20
        func series(_ v: Float) -> PackedSeries { PackedSeries([Float](repeating: v, count: n)) }
        var g = ReviewDigest(start: 0, bin: 0.25, count: n, analysisFPS: 30, coverage: series(1),
                             speed: ["L_arm": series(0.4), "R_arm": series(0.2), "L_leg": series(0.3), "R_leg": series(0.1)],
                             active: ["L_arm": series(1), "R_arm": series(0), "L_leg": series(1), "R_leg": series(1)],
                             angle: ["elbow_L": series(150), "elbow_R": series(90), "knee_L": series(170), "knee_R": series(168)],
                             headYaw: series(0), motion: series(0.3), armBalanceSeries: series(0.3), legBalanceSeries: series(-0.2),
                             activeFraction: ["L_arm": 0.5, "R_arm": 0.1, "L_leg": 0.4, "R_leg": 0.4],
                             angleRange: ["elbow_L": [60, 170], "elbow_R": [80, 100], "knee_L": [160, 175], "knee_R": [160, 175]],
                             armBalance: 0.3, legBalance: -0.2, trackedFraction: 1, headTurn: [1, 0, 0], speedScale: 0.5)
        g.hip = ["hip_L": series(170), "hip_R": series(170)]
        g.hipRange = ["hip_L": [165, 175]]
        g.lift = ["L_arm": series(0.2), "L_leg": series(0.1)]
        g.liftP90 = ["L_arm": 0.3, "L_leg": 0.2]
        g.legPhase = series(0.5); g.legPhaseMean = 0.5
        g.sync = series(0.2); g.syncMean = 0.2
        let whole = g.reporting(seen: BodyCoverage.of(track: track(legsIn: 1)))
        var same = g
        same.seen = whole.seen
        check(whole == same && whole.seen?.legsSeen == true, "legs in the picture: the digest is the same, with what was seen noted")
        let upper = g.reporting(seen: table)
        check(upper.speed.keys.sorted() == ["L_arm", "R_arm"] && upper.active.keys.sorted() == ["L_arm", "R_arm"] && upper.activeFraction["L_leg"] == nil,
              "legs not in the picture: no leg speed or activity is reported")
        check(upper.angle.keys.sorted() == ["elbow_L", "elbow_R"] && upper.angleRange.keys.sorted() == ["elbow_L", "elbow_R"] && upper.hipRange == [:]
              && upper.hip == [:], "…no knee or hip angle")
        check(upper.legBalance == nil && upper.legBalanceSeries.values.allSatisfy { $0.isNaN } && upper.legPhaseMean == nil && upper.syncMean == nil
              && upper.lift?.keys.sorted() == ["L_arm"] && upper.liftP90?["L_leg"] == nil, "…no leg balance, lift or four-limb pattern")
        check(upper.is3D && upper.angle["elbow_L"] == g.angle["elbow_L"] && upper.armBalance == 0.3 && upper.speed["R_arm"] == g.speed["R_arm"],
              "the arms and the trunk are reported as before, and a 3D digest stays one")
        check(g.reporting(seen: nil) == g, "what was seen is not known: nothing is hidden")
        check(ReviewDigest.currentVersion == 4, "stored digests are made again, with what the camera saw")
    }

    // MARK: the album, arranged

    static func arrangement() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        func at(_ month: Int, _ day: Int, _ hour: Int = 10) -> Date { cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))! }
        func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))! }
        let items = [
            RecordingItem(id: id(1), date: at(3, 2), exerciseID: "neck_turn", planID: "plan.a"),
            RecordingItem(id: id(2), date: at(3, 2, 11), exerciseID: "neck_nod", planID: "plan.a"),
            RecordingItem(id: id(3), date: at(3, 9), exerciseID: "neck_turn", planID: "plan.a"),
            RecordingItem(id: id(4), date: at(4, 1), exerciseID: "twist", planID: "plan.b"),
            RecordingItem(id: id(5), date: at(3, 20), exerciseID: "neck_turn"),
            RecordingItem(id: id(6), date: at(4, 3), isCheck: true),
            RecordingItem(id: id(7), date: at(2, 14)),
        ]
        let byDate = RecordingGroups.arrange(items, by: .date, byDay: false, calendar: cal)
        check(byDate.count == 1 && byDate[0].key == .all && byDate[0].count == 7 && byDate[0].buckets.map(\.date) == [at(4, 1, 0), at(3, 1, 0), at(2, 1, 0)],
              "by date alone: one group, the months newest first (as before)")
        check(byDate[0].buckets[0].ids == [id(6), id(4)] && byDate[0].buckets[1].ids == [id(5), id(3), id(2), id(1)], "…each month's videos newest first")
        let byPlan = RecordingGroups.arrange(items, by: .plan, byDay: true, calendar: cal)
        check(byPlan.map(\.key) == [.plan("plan.b"), .plan("plan.a"), .noPlan, .checks, .other],
              "by training plan: the plans by their newest video, then exercises outside a plan, the checks' videos, the rest")
        check(byPlan[1].count == 3 && byPlan[1].buckets.map(\.date) == [at(3, 9, 0), at(3, 2, 0)] && byPlan[1].buckets[1].ids == [id(2), id(1)],
              "…inside a plan, by day, newest first")
        check(RecordingGroups.arrange(items, by: .plan, byDay: false, calendar: cal)[1].buckets.map(\.ids) == [[id(3), id(2), id(1)]], "…or by month")
        // Three levels by training plan (2026-11-28): the plan, each of its exercises, that exercise's days or months.
        let planA = byPlan[1]
        check(planA.children.map(\.key) == [.exercise("neck_turn"), .exercise("neck_nod")] && byPlan[0].children.map(\.key) == [.exercise("twist")],
              "by training plan, one level further: the plan's exercises, by their newest video")
        check(planA.children[0].count == 2 && planA.children[0].buckets.map(\.ids) == [[id(3)], [id(1)]] && planA.children[1].buckets.map(\.ids) == [[id(2)]],
              "…each exercise with its own days, newest first")
        check(RecordingGroups.arrange(items, by: .plan, byDay: false, calendar: cal)[1].children[0].buckets.map(\.ids) == [[id(3), id(1)]], "…or its own months")
        check(byPlan[2].key == .noPlan && byPlan[2].children.map(\.key) == [.exercise("neck_turn")] && byPlan[2].children[0].buckets.map(\.ids) == [[id(5)]],
              "recorded exercises outside a plan are divided by exercise too")
        check(byPlan.filter { !$0.children.isEmpty }.allSatisfy { g in
                  g.children.map(\.count).reduce(0, +) == g.count && g.children.flatMap { $0.buckets.flatMap(\.ids) }.sorted { $0.uuidString < $1.uuidString } == g.buckets.flatMap(\.ids).sorted { $0.uuidString < $1.uuidString }
              }, "under a plan every video is under exactly one of its exercises")
        check(planA.children.allSatisfy { $0.children.isEmpty } && byPlan[3].children.isEmpty && byPlan[4].children.isEmpty, "an exercise, the checks' videos and the rest are not divided further")
        let twoPlans = RecordingGroups.arrange(items + [RecordingItem(id: id(8), date: at(4, 2), exerciseID: "neck_turn", planID: "plan.b")], by: .plan, byDay: true, calendar: cal)
        check(twoPlans[0].key == .plan("plan.b") && twoPlans[0].children.map(\.key) == [.exercise("neck_turn"), .exercise("twist")] && twoPlans[1].children[0].count == 2,
              "the same exercise in two plans: under each plan with that plan's videos only")
        let odd = RecordingGroups.arrange([RecordingItem(id: id(9), date: at(5, 1), exerciseID: "a", planID: "p"), RecordingItem(id: id(10), date: at(5, 2), planID: "p")], by: .plan, byDay: true, calendar: cal)
        check(odd.count == 1 && odd[0].count == 2 && odd[0].children.isEmpty, "a plan's group with a video that names no exercise is not divided: nothing goes out of sight")
        check(RecordingGroups.isOpen(only: true, toggled: false) && !RecordingGroups.isOpen(only: false, toggled: false)
              && !RecordingGroups.isOpen(only: true, toggled: true) && RecordingGroups.isOpen(only: false, toggled: true),
              "a plan's only exercise is open and the others closed, until one is opened or closed by hand")
        let byExercise = RecordingGroups.arrange(items, by: .exercise, byDay: true, calendar: cal)
        check(byExercise.map(\.key) == [.exercise("twist"), .exercise("neck_turn"), .exercise("neck_nod"), .checks, .other],
              "by exercise: each exercise by its newest video, whatever plan it was in; then the checks' videos and the rest")
        check(byExercise[1].count == 3 && byExercise[1].buckets.map(\.ids) == [[id(5)], [id(3)], [id(1)]] && byExercise[1].latest == at(3, 20),
              "…an exercise gathers its videos from every plan and from outside one")
        check(byDate[0].children.isEmpty && byExercise.allSatisfy { $0.children.isEmpty }, "by date and by exercise there is no further level (as before)")
        check(Set(byPlan.flatMap { $0.buckets.flatMap(\.ids) }) == Set(items.map(\.id)) && Set(byExercise.flatMap { $0.buckets.flatMap(\.ids) }).count == 7,
              "no arrangement loses a video")
        check(RecordingGroups.arrange([], by: .plan, byDay: true).isEmpty && Set(byPlan.map(\.id)).count == byPlan.count, "an empty album has no groups; group identities are distinct")
        // The plan travels from the session's record to each video's link.
        var record = ExerciseSessionRecord(id: UUID(), startedAt: at(3, 2), title: "Plan A · Session 1", items: [], pace: "normal")
        let seg = UUID()
        var attempt = ExerciseAttemptRecord(id: UUID(), exerciseID: "neck_turn", ordinal: 0, cycles: 3, startedAt: record.startedAt)
        attempt.segments.append(RecordingSegmentRecord(id: seg, fileName: ExerciseSessionStore.videoName(seg), startHost: 1, startExact: true, movement: []))
        record.attempts = [attempt]
        check(record.link(for: seg)?.plan == nil, "a session outside a plan: its videos carry no plan")
        record.plan = PlanOrigin(planID: "plan.a", session: 0, planName: "Plan A")
        check(record.link(for: seg)?.plan == PlanOrigin(planID: "plan.a", session: 0, planName: "Plan A"), "a plan's session: each video's link carries the plan, with its name as it was")
        let old = #"{"sessionID":"00000000-0000-0000-0000-000000000001","attemptID":"00000000-0000-0000-0000-000000000002","segmentID":"00000000-0000-0000-0000-000000000003","exerciseID":"neck_turn"}"#
        check((try? JSONDecoder().decode(ExerciseLink.self, from: Data(old.utf8)))?.plan == nil, "a link stored before plans were kept still reads")
    }

    // MARK: the repeated movements of a hand and a foot: the curve the count reads

    static func repeatedMovements() {
        func part(_ task: String, _ side: String) -> [TaskWindow] { [TaskWindow(task: task, side: side, start: 2, planned: 10)] }
        func counted(_ e: MovementTasksEstimate) -> Int { e.tasks.first?.count ?? -1 }
        /// The value of the curve at a moment (its nearest sample).
        func value(_ p: NeuroPartTrack, at t: Double) -> Double {
            let i = p.times.indices.min { abs(p.times[$0] - t) < abs(p.times[$1] - t) } ?? 0
            return p.lines[0].values[i]
        }

        // Finger tapping.
        let tap = handSeries(task: "finger_tap")
        let taps = counted(NeuroMeasures.handMoves(tap, segments: part("finger_tap", "right")))
        let tapCurve = NeuroTracks.tracks(hands: tap, segments: part("finger_tap", "right"))
        check((28...31).contains(taps), "the synthetic hand taps about thirty times in ten seconds (the measure counts \(taps))")
        check(tapCurve.count == 1 && tapCurve[0].task == "finger_tap" && tapCurve[0].side == "right" && tapCurve[0].index == 0
              && tapCurve[0].lines.map(\.key) == ["finger_gap"] && tapCurve[0].lines[0].unit == "pct_palm",
              "finger tapping has a curve: the gap between thumb and index finger, in % of the palm's length")
        check(tapCurve[0].marks.count == taps, "…with one dot for every tap the measure counted (\(tapCurve[0].marks.count))")
        let gap = tapCurve[0].lines[0].values.filter(\.isFinite)
        check(gap.min()! > 5 && gap.min()! < 30 && gap.max()! > 70 && gap.max()! < 95,
              "…between the known 10 % and 90 % of the palm (\(Int(gap.min()!)) to \(Int(gap.max()!)) once smoothed as the count reads it)")
        check(tapCurve[0].marks.allSatisfy { $0 >= 2 && $0 <= 12 && value(tapCurve[0], at: $0) > 60 } && tapCurve[0].times.first! >= 2 && tapCurve[0].times.last! <= 12,
              "…each dot on a peak of the curve, inside the part the app timed")
        check(tapCurve[0].seen == 1, "…and all of the part seen")
        let x = NeuroMeasures.handSignal(tap, 1, "finger_tap", 2, 12)
        check(NeuroMeasures.cycles(tap.times, x, 2, 12, floor: NeuroMeasures.handFloor("finger_tap")) == NeuroMeasures.cycleTrace(tap.times, x, 2, 12, floor: NeuroMeasures.handFloor("finger_tap")).stats,
              "the numbers are the same with or without the trace")

        // The hand out of the picture for part of the time.
        let partly = handSeries(task: "finger_tap", hidden: 0.3)
        let partlyCurve = NeuroTracks.tracks(hands: partly, segments: part("finger_tap", "right"))
        check(partlyCurve.count == 1 && near(partlyCurve[0].seen, 0.7, 0.02) && partlyCurve[0].marks.count == counted(NeuroMeasures.handMoves(partly, segments: part("finger_tap", "right"))),
              "a hand hidden for three of the ten seconds: seen 70 %, the dots still the count")
        let mostly = handSeries(task: "finger_tap", hidden: 0.5)
        let mostlyCurve = NeuroTracks.tracks(hands: mostly, segments: part("finger_tap", "right"))
        check(NeuroMeasures.handMoves(mostly, segments: part("finger_tap", "right")).tasks.first?.count == nil
              && mostlyCurve.count == 1 && mostlyCurve[0].marks.isEmpty && near(mostlyCurve[0].seen, 0.5, 0.02),
              "seen too little to count: what was seen is still drawn, with no dots and no number")
        check(NeuroTracks.tracks(hands: tap, segments: part("finger_tap", "left")).isEmpty, "a hand that was not in the picture has no curve")
        check(NeuroTracks.tracks(hands: tap, segments: [TaskWindow(task: "drift", side: "both", start: 2, planned: 10), TaskWindow(task: "finger_nose", side: "right", start: 2, planned: 10)]).isEmpty,
              "the hand points draw the hand tasks only")

        // Opening and closing; turning.
        let open = handSeries(task: "open_close", rate: 2)
        let openCurve = NeuroTracks.tracks(hands: open, segments: part("open_close", "right"))
        let opening = openCurve.first?.lines[0].values.filter(\.isFinite) ?? []
        check(openCurve.count == 1 && openCurve[0].lines.map(\.key) == ["hand_opening"] && openCurve[0].lines[0].unit == "pct_palm"
              && openCurve[0].marks.count == counted(NeuroMeasures.handMoves(open, segments: part("open_close", "right"))) && (18...21).contains(openCurve[0].marks.count)
              && (opening.min() ?? 0) > 70 && (opening.max() ?? 999) < 185,
              "opening and closing: the wrist to the fingertips, about twenty movements, each with its dot")
        let turn = handSeries(task: "pron_sup", rate: 2)
        let turnCurve = NeuroTracks.tracks(hands: turn, segments: part("pron_sup", "right"))
        let turned = turnCurve.first?.lines[0].values.filter(\.isFinite) ?? []
        check(turnCurve.count == 1 && turnCurve[0].lines.map(\.key) == ["hand_turn"] && turnCurve[0].lines[0].unit == "deg"
              && turnCurve[0].marks.count == counted(NeuroMeasures.handMoves(turn, segments: part("pron_sup", "right"))),
              "turning the hand: the turn in degrees, each one counted with its dot")
        check(abs(BM.median(turned)) < 3 && (turned.max() ?? 0) > 45 && (turned.max() ?? 999) < 65 && (turned.min() ?? 0) < -45,
              "…around its middle position: about ±60° (\(Int(turned.min() ?? 0))° to \(Int(turned.max() ?? 0))°)")

        // Leg lifts and toe tapping, from the body's track.
        let lift = footSeries(task: "leg_agility")
        let lifts = counted(NeuroMeasures.footMoves(lift, segments: part("leg_agility", "right")))
        let liftCurve = NeuroTracks.tracks(lift, segments: part("leg_agility", "right"))
        let height = liftCurve.first?.lines[0].values.filter(\.isFinite) ?? []
        check((14...16).contains(lifts) && liftCurve.count == 1 && liftCurve[0].lines.map(\.key) == ["foot_height"] && liftCurve[0].lines[0].unit == "cm"
              && liftCurve[0].marks.count == lifts, "leg lifts: the foot's height in centimetres, fifteen lifts, each with its dot")
        check((height.min() ?? -9) > -1.5 && (height.max() ?? 0) > 4 && (height.max() ?? 99) < 11.5,
              "…above where the foot rests: from about 0 to the lift's height (\(String(format: "%.1f", height.min() ?? 0)) to \(String(format: "%.1f", height.max() ?? 0)) cm)")
        let flat = footSeries(task: "leg_agility", is3D: false)
        let flatCurve = NeuroTracks.tracks(flat, segments: part("leg_agility", "right"))
        check(flatCurve.count == 1 && flatCurve[0].lines.map(\.key) == ["foot_height_shin"] && flatCurve[0].lines[0].unit == "pct_shin"
              && flatCurve[0].marks.count == counted(NeuroMeasures.footMoves(flat, segments: part("leg_agility", "right")))
              && near(flatCurve[0].lines[0].values.filter(\.isFinite).max(), 25, 6),
              "…from a 2D track: in % of the shin's length (a 10 cm lift of a 40 cm shin: about 25 %)")
        let toe = footSeries(task: "toe_tap")
        let toeCurve = NeuroTracks.tracks(toe, segments: part("toe_tap", "right"))
        check(toeCurve.count == 1 && toeCurve[0].lines.map(\.key) == ["toe_height"] && toeCurve[0].lines[0].unit == "cm"
              && toeCurve[0].marks.count == counted(NeuroMeasures.footMoves(toe, segments: part("toe_tap", "right"))) && (14...16).contains(toeCurve[0].marks.count),
              "toe tapping: the toes above the heel in centimetres, each tap with its dot")
        check(NeuroTracks.tracks(footSeries(task: "toe_tap", is3D: false), segments: part("toe_tap", "right")).isEmpty
              && NeuroMeasures.footMoves(footSeries(task: "toe_tap", is3D: false), segments: part("toe_tap", "right")).tasks.first?.flags == ["needs_3d"],
              "toe tapping needs the 3D track: without it no curve, as there is no number")
        check(NeuroTracks.tracks(lift, segments: part("leg_agility", "left")).first.map { $0.marks.isEmpty } ?? true, "the foot that stayed down has no dots")
    }

    // MARK: the figure drawn seated

    static func seated() {
        var t = HMRTrack(header: HMRTrackHeader(network: "test", fitCrops: 0, requestedFPS: 30, durationSeconds: 2, frameWidth: 720, frameHeight: 1280,
                                                focal: 1500, complete: true))
        let frames = 60
        func put(_ row: inout [Float], _ j: Int, _ p: SIMD3<Float>) { row[j * 3] = p.x; row[j * 3 + 1] = p.y; row[j * 3 + 2] = p.z }
        for i in 0..<frames {
            var row = [Float](repeating: 0, count: HMRTrack.J * 3)
            let sway = 0.03 * sin(Float(i) * 0.3)
            // Facing the camera (the person's left on the picture's right), y down, z away; the model's guessed legs
            // hang straight down and wander.
            put(&row, MHR70.leftShoulder, SIMD3(0.19 + sway, -0.50, 3))
            put(&row, MHR70.rightShoulder, SIMD3(-0.19 + sway, -0.50, 3))
            put(&row, MHR70.leftHip, SIMD3(0.10, 0, 3))
            put(&row, MHR70.rightHip, SIMD3(-0.10, 0, 3))
            put(&row, MHR70.leftKnee, SIMD3(0.10 + sway, 0.44, 3 + sway))
            put(&row, MHR70.rightKnee, SIMD3(-0.10, 0.44, 3 - sway))
            put(&row, MHR70.leftAnkle, SIMD3(0.10 + 2 * sway, 0.84, 3))
            put(&row, MHR70.rightAnkle, SIMD3(-0.10, 0.84, 3 + 2 * sway))
            put(&row, MHR70.leftWrist, SIMD3(0.30, -0.2 + sway, 2.8))
            t.times.append(Double(i) / 30)
            t.valid.append(i != 7)                         // one frame without a person
            t.j3d.append(contentsOf: row)
            t.j2d.append(contentsOf: [Float](repeating: 0, count: HMRTrack.J * 2))
        }
        let s = t.seatedForDisplay()
        let lk = s.point3D(0, MHR70.leftKnee), la = s.point3D(0, MHR70.leftAnkle), lh = s.point3D(0, MHR70.leftHip)
        check(lk.z < lh.z - 0.35 && abs(lk.y - lh.y) < 0.05 && abs(lk.x - lh.x) < 0.02, "seated: the knee is in front of the hip, towards the camera, at hip height")
        check(la.y > lk.y + 0.3 && abs(la.z - lk.z) < 0.05, "…the ankle below the knee")
        let thigh = ((lk.x - lh.x) * (lk.x - lh.x) + (lk.y - lh.y) * (lk.y - lh.y) + (lk.z - lh.z) * (lk.z - lh.z)).squareRoot()
        check(abs(thigh - 0.44) < 0.02, "the legs keep the person's own proportions (thigh \(String(format: "%.2f", thigh)) m)")
        let still = (0..<frames).filter { $0 != 7 }.allSatisfy { i in
            HMRTrack.seatedJoints.allSatisfy { s.point3D(i, $0) == s.point3D(0, $0) }
        }
        check(still, "the legs stay still from frame to frame")
        check((0..<frames).allSatisfy { s.point3D($0, MHR70.leftShoulder) == t.point3D($0, MHR70.leftShoulder) && s.point3D($0, MHR70.leftWrist) == t.point3D($0, MHR70.leftWrist)
              && s.point3D($0, MHR70.leftHip) == t.point3D($0, MHR70.leftHip) }, "the trunk and the arms are as filmed")
        check(s.point3D(7, MHR70.leftKnee) == t.point3D(7, MHR70.leftKnee) && s.valid == t.valid && s.times == t.times, "a frame without a person is left alone")
        let rk = s.point3D(0, MHR70.rightKnee), toe = s.point3D(0, MHR70.leftBigToe)
        check(rk.x < lk.x && toe.z < la.z && toe.y > la.y, "left and right stay on their sides; the feet point forward on the floor")
        var empty = HMRTrack(header: t.header)
        empty.times = [0]; empty.valid = [false]
        empty.j3d = [Float](repeating: 0, count: HMRTrack.J * 3)
        check(empty.seatedForDisplay().j3d == empty.j3d, "no person in any frame: unchanged")
    }
}
