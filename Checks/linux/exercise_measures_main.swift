// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The exercise measures (MoveWell/ExerciseAnalysis), checked without iOS (Checks/linux/run.sh) on synthetic people:
// a jointed figure is posed with known angles — the head turned 60° to each side, an arm raised to 90°, the trunk
// leant 30° — and seen by a camera that is tilted, rolled, turned and off to one side, with keypoint noise and missing
// frames; the measures must give the angles back. Also the labels of a video's time, the table of measures against the
// library, and what is kept with a video. Synthetic keypoints only: how well InstantHMR's keypoints carry these
// angles on real people is a device and validation question (VALIDATION.md).
import Foundation

private var passed = 0
private func check(_ ok: @autoclosure () -> Bool, _ what: String, line: UInt = #line) {
    guard ok() else { print("✗ \(what) (line \(line))"); exit(1) }
    passed += 1
    print("✓ \(what)")
}
private func near(_ a: Double?, _ b: Double, _ tolerance: Double) -> Bool { a.map { abs($0 - b) <= tolerance } ?? false }

// MARK: a jointed figure

private typealias V = EVec

/// The person's own frame: x to their left, y up, z out of the chest (metres).
private struct Pose {
    /// The head: turned to the left (+), tipped up (+), tilted to the left shoulder (+), in degrees; glided forward (m).
    var yaw = 0.0, pitch = 0.0, roll = 0.0, glide = 0.0
    /// The trunk about the hips: leaning forward (+), bending to the left (+); the shoulders twisted to the left (+).
    var lean = 0.0, bend = 0.0, twist = 0.0
    /// Each arm: raised by `raise` degrees from hanging, in the plane `plane` degrees from straight ahead (90: out to its
    /// own side; negative raise planes are not used — `back` draws it behind instead), the elbow bent, the forearm
    /// turned about the upper arm (`turn`, from `forearmZero` towards `forearmNinety`).
    var raise = [8.0, 8.0], plane = [90.0, 90.0], back = [0.0, 0.0], elbow = [5.0, 5.0], turn = [0.0, 0.0]
    /// What the forearm's turn goes from and to, in the person's frame, for the left arm (mirrored for the right).
    var forearmZero = V(0, 0, 1), forearmNinety = V(0, 1, 0)
    /// Each shoulder lifted (m).
    var lift = [0.0, 0.0]
}

private func rad(_ d: Double) -> Double { d * Double.pi / 180 }
private func rotX(_ a: Double, _ p: V) -> V { V(p.x, cos(a) * p.y - sin(a) * p.z, sin(a) * p.y + cos(a) * p.z) }
private func rotY(_ a: Double, _ p: V) -> V { V(cos(a) * p.x + sin(a) * p.z, p.y, -sin(a) * p.x + cos(a) * p.z) }
private func rotZ(_ a: Double, _ p: V) -> V { V(cos(a) * p.x - sin(a) * p.y, sin(a) * p.x + cos(a) * p.y, p.z) }

/// The 13 keypoints of a pose, in the person's frame.
private func joints(_ q: Pose) -> [V] {
    let hipMid = V(0, 0.95, 0)
    let neck = V(0, 1.50, 0)
    // The upper body turns about the hips: twist about the trunk's axis first, then bend, then lean.
    func upper(_ p: V) -> V {
        var r = p - hipMid
        r = rotY(rad(q.twist), r)
        r = rotZ(-rad(q.bend), r)
        r = rotX(rad(q.lean), r)
        return hipMid + r
    }
    func head(_ p: V) -> V {
        var r = p - neck
        r = rotZ(-rad(q.roll), r)
        r = rotX(-rad(q.pitch), r)
        r = rotY(rad(q.yaw), r)
        return upper(neck + r + V(0, 0, q.glide))
    }
    let ears = neck + V(0, 0.12, 0.01)
    var out = [V](repeating: EV.nan, count: ExercisePoseSeries.Joint.allCases.count)
    func set(_ j: ExercisePoseSeries.Joint, _ p: V) { out[j.rawValue] = p }
    set(.nose, head(ears + V(0, -0.02, 0.10)))
    set(.leftEar, head(ears + V(0.075, 0, 0)))
    set(.rightEar, head(ears + V(-0.075, 0, 0)))
    set(.leftHip, V(0.09, 0.95, 0))
    set(.rightHip, V(-0.09, 0.95, 0))
    for (k, side) in [(0, 1.0), (1, -1.0)] {
        let shoulder = V(side * 0.18, 1.45 + q.lift[k], 0)
        let tip = V(side * 0.20, 1.47 + q.lift[k], 0)
        // The upper arm: from hanging, raised in its plane; or drawn back behind the trunk.
        let t = rad(q.raise[k]), ph = rad(q.plane[k])
        var d = V(side * sin(t) * sin(ph), -cos(t), sin(t) * cos(ph))
        if q.back[k] > 0 { d = V(0, -cos(rad(q.back[k])), -sin(rad(q.back[k]))) }
        let elbow = shoulder + d * 0.30
        // The forearm: bent by `elbow` from the upper arm's line, towards a direction at right angles to the upper arm.
        let zero = V(q.forearmZero.x * side, q.forearmZero.y, q.forearmZero.z)
        let ninety = V(q.forearmNinety.x * side, q.forearmNinety.y, q.forearmNinety.z)
        let g = rad(q.turn[k])
        let towards = EV.unit(EV.reject(zero * cos(g) + ninety * sin(g), from: d))
        let b = rad(q.elbow[k])
        let wrist = elbow + (d * cos(b) + towards * sin(b)) * 0.26
        set(k == 0 ? .leftShoulder : .rightShoulder, upper(shoulder))
        set(k == 0 ? .leftAcromion : .rightAcromion, upper(tip))
        set(k == 0 ? .leftElbow : .rightElbow, upper(elbow))
        set(k == 0 ? .leftWrist : .rightWrist, upper(wrist))
    }
    return out
}

/// Where the camera is and how it is held.
private struct Camera {
    /// The person turned away from facing the camera (degrees, about their own up).
    var bodyYaw = 0.0
    /// The camera leant back (tilt), rolled, and panned (degrees).
    var tilt = 0.0, roll = 0.0, pan = 0.0
    var distance = 2.0
    var sideways = 0.0

    /// A point of the person's frame in the camera's (x right, y down, z away).
    func see(_ p: V) -> V {
        let turned = rotY(rad(bodyYaw), p)
        // Facing the camera: the person's left is the picture's right, up is −y, the chest points at the camera.
        var c = V(turned.x + sideways, -(turned.y - 1.2), -turned.z + distance)
        c = rotX(rad(tilt), c)
        c = rotZ(rad(roll), c)
        c = rotY(rad(pan), c)
        return c
    }
}

/// A small deterministic generator (xorshift) with a normal deviate.
private struct Random {
    var state: UInt64
    mutating func uniform() -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Double(state >> 11) / Double(1 << 53)
    }
    mutating func normal() -> Double {
        let u = max(1e-12, uniform()), v = uniform()
        return (-2 * log(u)).squareRoot() * cos(2 * Double.pi * v)
    }
}

/// A recording: `fps` frames a second for `seconds`, the pose at each time, seen by the camera, with noise (metres,
/// each coordinate) and frames dropped (`missing`: their share).
private func record(seconds: Double, fps: Double = 15, camera: Camera = Camera(), noise: Double = 0, missing: Double = 0,
                    seed: UInt64 = 7, hide: ((Double) -> Bool)? = nil, _ pose: (Double) -> Pose) -> ExercisePoseSeries {
    var rng = Random(state: seed &* 2685821657736338717 | 1)
    let n = Int((seconds * fps).rounded())
    var times: [Double] = []
    var points = [[V]](repeating: [], count: ExercisePoseSeries.Joint.allCases.count)
    for i in 0..<n {
        let t = Double(i) / fps
        times.append(t)
        let gone = (missing > 0 && rng.uniform() < missing) || (hide?(t) ?? false)
        let js = joints(pose(t))
        for (j, p) in js.enumerated() {
            if gone { points[j].append(EV.nan); continue }
            var c = camera.see(p)
            if noise > 0 { c += V(rng.normal(), rng.normal(), rng.normal()) * noise }
            points[j].append(c)
        }
    }
    return ExercisePoseSeries(times: times, points: points)
}

/// A session's window: the exercise begins at `start`, `cycles` demonstrations of `cycle` seconds at `rate`.
private func window(start: Double, cycle: Double, cycles: Int, rate: Double = 1) -> MovementWindow {
    var w = MovementWindow(start: start, end: start + Double(cycles) * cycle / rate, clock: "exact")
    w.cycleSeconds = cycle; w.rate = rate; w.position = 0; w.cycles = cycles
    return w
}

/// A movement that follows the figure `lag` seconds late: 0 before it begins, then one sine per cycle, to `up` on its
/// positive half and `down` on its negative half, ending still after `cycles`.
private func wave(_ t: Double, start: Double, cycle: Double, cycles: Int, up: Double, down: Double, lag: Double = 0.3) -> Double {
    let x = t - start - lag
    guard x > 0, x < Double(cycles) * cycle else { return 0 }
    let s = sin(2 * Double.pi * x / cycle)
    return s >= 0 ? s * up : s * down
}

/// Out and back once per cycle (a raise, a curl): 0 … 1 … 0.
private func pulse(_ t: Double, start: Double, cycle: Double, cycles: Int, lag: Double = 0.3) -> Double {
    let x = t - start - lag
    guard x > 0, x < Double(cycles) * cycle else { return 0 }
    return 0.5 - 0.5 * cos(2 * Double.pi * x / cycle)
}

private func measure(_ series: ExercisePoseSeries, _ exercise: String, _ w: MovementWindow, duration: Double,
                     kinds: [ExerciseMeasureKind]? = nil) -> ExerciseMeasureSummary? {
    ExerciseMovementAnalyzer.analyse(series, exerciseID: exercise, windows: [w], duration: duration, kinds: kinds)?.summary
}

@main struct MeasuresHarness {
    static func main() throws {
        try catalog()
        frames()
        head()
        arms()
        shoulders()
        trunk()
        cameras()
        robustness()
        labels()
        try summary()
        trends()
        print("exercise measures: \(passed) checks passed")
    }

    // MARK: the table

    static func catalog() throws {
        struct LibraryFile: Decodable { struct E: Decodable { let id: String; let category: String }; let exercises: [E] }
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MOVEWELL_ROOT"]! + "/MoveWell/Features/Exercise/Library/motions.json")
        let lib = try JSONDecoder().decode(LibraryFile.self, from: Data(contentsOf: url)).exercises
        check(lib.allSatisfy { !ExerciseMeasureCatalog.measures(for: $0.id).isEmpty }, "every exercise of the library has a measure")
        check(Set(ExerciseMeasureCatalog.table.keys) == Set(lib.map(\.id)), "the table names the library's exercises and no others")
        check(ExerciseMeasureCatalog.table.values.allSatisfy { (1...2).contains($0.count) && Set($0).count == $0.count }, "one or two different measures each")
        let head: Set<ExerciseMeasureKind> = [.headTurn, .headNod, .headTilt, .headGlide]
        check(lib.filter { $0.category == "neck" }.allSatisfy { head.contains(ExerciseMeasureCatalog.measures(for: $0.id)[0]) },
              "a neck exercise's main measure is of the head")
        check(lib.filter { $0.category == "trunk" && $0.id != "deskbreak_chair_upper_back_stretch" }
                .allSatisfy { [.trunkLean, .trunkBend, .trunkTwist].contains(ExerciseMeasureCatalog.measures(for: $0.id)[0]) },
              "a trunk exercise's main measure is of the trunk")
        check(ExerciseMeasureCatalog.measures(for: "a_new_exercise").isEmpty, "an exercise the table does not know has no measure (and gets no numbers)")
        check(ExerciseMeasureKind.allCases.allSatisfy { k in ExerciseMeasureCatalog.table.values.contains { $0.contains(k) } }, "every measure is used by an exercise")
        check(ExerciseMeasureKind.headGlide.unit == .centimetres && ExerciseMeasureKind.shoulderLift.unit == .centimetres
              && ExerciseMeasureKind.allCases.filter { $0.unit == .centimetres }.count == 2, "angles in degrees; the glide and the lift in centimetres")
        check(ExerciseMeasureKind.allCases.filter(\.twoSided) == [.armRaise, .armBack, .elbowBend, .shoulderTurn, .shoulderLift],
              "the arms' measures have a left and a right; the others two sides of the start position")
    }

    // MARK: the frames of reference

    static func frames() {
        let still = record(seconds: 1) { _ in Pose() }
        let k = ExerciseKinematics(still)
        let f = k.trunk[5]!
        // Facing the camera: the person's left is the picture's right (+x), up is −y, the chest points at the camera (−z).
        check(near(f.u.x, 1, 1e-9) && near(f.v.y, -1, 1e-9) && near(f.w.z, -1, 1e-9), "the trunk's frame: left, up, out of the chest")
        var gone = still
        gone.points[ExercisePoseSeries.Joint.leftHip.rawValue][5] = EV.nan
        check(ExerciseKinematics(gone).trunk[5] == nil && ExerciseKinematics(gone).trunk[6] != nil, "no trunk frame without the hips in that frame")
        check(near(still.frameInterval, 1.0 / 15, 1e-9), "the time between frames")
        check(k.startFrame(from: 0, to: 0.1) == nil && k.startFrame(from: 0, to: 0.5) != nil, "the start position needs three tracked frames")
        // Smoothing: a single-frame spike is removed, a short gap bridged, a long one left.
        var x = [Double](repeating: 10, count: 30)
        x[12] = 90
        let t = (0..<30).map { Double($0) / 15 }
        check(ExerciseKinematics.smooth(x, times: t, interval: 1.0 / 15).allSatisfy { abs($0 - 10) < 1e-9 }, "a one-frame spike does not reach the signal")
        x[12] = 10; x[5] = .nan; x[6] = .nan
        check(ExerciseKinematics.smooth(x, times: t, interval: 1.0 / 15)[5].isFinite, "a gap of two frames is bridged")
        for i in 15..<25 { x[i] = .nan }
        check(ExerciseKinematics.smooth(x, times: t, interval: 1.0 / 15)[20].isNaN, "a gap of two thirds of a second stays a gap")
    }

    // MARK: the head

    static func head() {
        // Neck rotation: 60° to the left and 60° to the right, three demonstrations of 6 s after a 2 s lead-in.
        let w = window(start: 2, cycle: 6, cycles: 3)
        var s = record(seconds: 21.5) { t in var q = Pose(); q.yaw = wave(t, start: 2, cycle: 6, cycles: 3, up: 60, down: 60); return q }
        var r = measure(s, "deskbreak_neck_rotation", w, duration: 21.5)!
        check(r.measures.count == 1 && r.measures[0].kind == .headTurn && near(r.measures[0].first, 60, 1) && near(r.measures[0].second, 60, 1),
              "neck rotation: 60° to the left and 60° to the right are measured (±1°)")
        check(r.measures[0].each.map(\.number) == [1, 2, 3] && r.measures[0].each.allSatisfy { near($0.first, 60, 1) && near($0.second, 60, 1) },
              "…in each of the three demonstrations")
        check(near(r.measures[0].sweep, 120, 2) && r.measures[0].clear && r.demonstrations == 3 && near(r.tracked, 1, 1e-9) && near(r.seconds, 18, 1e-9),
              "the whole sweep, a clear movement, three demonstrations, fully tracked")
        // Unequal sides: 70° to the left, 40° to the right.
        s = record(seconds: 21.5) { t in var q = Pose(); q.yaw = wave(t, start: 2, cycle: 6, cycles: 3, up: 70, down: 40); return q }
        r = measure(s, "deskbreak_chair_neck_turn", w, duration: 21.5)!
        check(near(r.measures[0].first, 70, 1) && near(r.measures[0].second, 40, 1), "70° to the left, 40° to the right: each side is its own number")
        // Nod: 25° up, 35° down.
        let wn = window(start: 2, cycle: 4.8, cycles: 3)
        s = record(seconds: 18) { t in var q = Pose(); q.pitch = wave(t, start: 2, cycle: 4.8, cycles: 3, up: 25, down: 35); return q }
        r = measure(s, "deskbreak_neck_nod", wn, duration: 18)!
        check(r.measures[0].kind == .headNod && near(r.measures[0].first, 25, 1) && near(r.measures[0].second, 35, 1), "nod: 25° up and 35° down")
        // Side tilt: 24° to each shoulder.
        s = record(seconds: 21.5) { t in var q = Pose(); q.roll = wave(t, start: 2, cycle: 6, cycles: 3, up: 24, down: 24); return q }
        r = measure(s, "deskbreak_neck_side_tilt", w, duration: 21.5)!
        check(r.measures[0].kind == .headTilt && near(r.measures[0].first, 24, 1) && near(r.measures[0].second, 24, 1), "side tilt: 24° to each side")
        // Chin tuck: the head glides 4 cm back over the shoulders, level.
        let wc = window(start: 2, cycle: 3, cycles: 3)
        s = record(seconds: 12.5) { t in var q = Pose(); q.glide = -0.04 * pulse(t, start: 2, cycle: 3, cycles: 3); return q }
        r = measure(s, "deskbreak_chin_tuck", wc, duration: 12.5)!
        check(r.measures.map(\.kind) == [.headGlide, .headNod] && near(r.measures[0].second, 4, 0.3) && near(r.measures[0].first, 0, 0.3),
              "chin tuck: 4 cm back, nothing forward")
        check(!r.measures[1].clear, "…a level glide is not a nod")
        // With a 6° nod down as well: the nod is its own measure (and, the ears being above the neck, takes some of the glide back).
        s = record(seconds: 12.5) { t in
            var q = Pose(); let p = pulse(t, start: 2, cycle: 3, cycles: 3); q.glide = -0.04 * p; q.pitch = -6 * p; return q
        }
        r = measure(s, "deskbreak_chin_tuck", wc, duration: 12.5)!
        check(near(r.measures[1].second, 6, 1) && r.measures[1].clear && near(r.measures[0].second, 4 - 100 * 0.12 * sin(6 * Double.pi / 180), 0.3),
              "a chin tuck with a small nod: 6° down, and the glide the ears really made")
        // The start position is where the person was, not straight ahead: begun 15° to the left, the sides are from there.
        s = record(seconds: 21.5) { t in var q = Pose(); q.yaw = 15 + wave(t, start: 2, cycle: 6, cycles: 3, up: 45, down: 45); return q }
        r = measure(s, "deskbreak_neck_rotation", w, duration: 21.5)!
        check(near(r.measures[0].first, 45, 1) && near(r.measures[0].second, 45, 1), "the sides are counted from the video's own start position")
        // Turning the whole body is not a turn of the neck.
        s = record(seconds: 21.5) { t in var q = Pose(); q.twist = wave(t, start: 2, cycle: 6, cycles: 3, up: 40, down: 40); return q }
        r = measure(s, "deskbreak_neck_rotation", w, duration: 21.5)!
        check(!r.measures[0].clear && (r.measures[0].first ?? 0) < 2 && (r.measures[0].second ?? 0) < 2,
              "the shoulders turning with the head (a twist of the trunk) is not a turn of the neck")
        // A still person: no clear movement, not a small number passed off as one.
        s = record(seconds: 21.5, noise: 0.004) { _ in Pose() }
        r = measure(s, "deskbreak_neck_rotation", w, duration: 21.5)!
        check(!r.measures[0].clear, "a person who did not move: no clear movement (with keypoint noise of 4 mm)")
    }

    // MARK: the arms

    static func arms() {
        let w = window(start: 2, cycle: 2.6, cycles: 3)
        // Front raise: the left arm to 90°, the right to 70°.
        var s = record(seconds: 11.5) { t in
            var q = Pose(); let p = pulse(t, start: 2, cycle: 2.6, cycles: 3)
            q.plane = [0, 0]; q.raise = [8 + 82 * p, 8 + 62 * p]; return q
        }
        var r = measure(s, "deskbreak_front_raise", w, duration: 11.5)!
        check(r.measures[0].kind == .armRaise && near(r.measures[0].first, 90, 1.5) && near(r.measures[0].second, 70, 1.5),
              "front raise: the left arm to 90°, the right to 70°")
        check(r.measures[0].sweep == nil, "the two arms are not added up")
        // Lateral raise: out to the side to 85°, both.
        s = record(seconds: 11.5) { t in var q = Pose(); let p = pulse(t, start: 2, cycle: 2.6, cycles: 3); q.raise = [8 + 77 * p, 8 + 77 * p]; return q }
        r = measure(s, "deskbreak_lateral_raise", w, duration: 11.5)!
        check(near(r.measures[0].first, 85, 1.5) && near(r.measures[0].second, 85, 1.5), "lateral raise: 85° on each side (the same measure, whatever the plane)")
        // Overhead: 170°.
        s = record(seconds: 11.5) { t in var q = Pose(); let p = pulse(t, start: 2, cycle: 2.6, cycles: 3); q.plane = [0, 0]; q.raise = [8 + 162 * p, 8 + 162 * p]; return q }
        r = measure(s, "deskbreak_chair_reach_up_stretch", w, duration: 11.5)!
        check(near(r.measures[0].first, 170, 2) && near(r.measures[0].second, 170, 2), "overhead reach: 170°")
        // Biceps curl: the elbows from 5° to 140°.
        s = record(seconds: 11.5) { t in var q = Pose(); let p = pulse(t, start: 2, cycle: 2.6, cycles: 3); q.elbow = [5 + 135 * p, 5 + 115 * p]; return q }
        r = measure(s, "deskbreak_biceps_curl", w, duration: 11.5)!
        check(r.measures[0].kind == .elbowBend && near(r.measures[0].first, 140, 1.5) && near(r.measures[0].second, 120, 1.5),
              "biceps curl: the left elbow bent to 140°, the right to 120°")
        // Scapular squeeze: the upper arms drawn 30° back.
        s = record(seconds: 11.5) { t in var q = Pose(); let p = pulse(t, start: 2, cycle: 2.6, cycles: 3); q.back = [30 * p, 30 * p]; q.elbow = [90, 90]; return q }
        r = measure(s, "deskbreak_scapular_squeeze", w, duration: 11.5)!
        check(r.measures[0].kind == .armBack && near(r.measures[0].first, 30, 1.5) && near(r.measures[0].second, 30, 1.5), "scapular squeeze: the upper arms 30° behind the trunk")
        // Goalposts: upper arms out to the side, elbows at a right angle, forearms from forward to up (90°).
        s = record(seconds: 11.5) { t in
            var q = Pose(); let p = pulse(t, start: 2, cycle: 2.6, cycles: 3)
            q.raise = [90, 90]; q.elbow = [90, 90]; q.turn = [90 * p, 60 * p]; return q
        }
        r = measure(s, "deskbreak_goalpost_rotation", w, duration: 11.5)!
        check(r.measures[0].kind == .shoulderTurn && near(r.measures[0].first, 90, 2) && near(r.measures[0].second, 60, 2),
              "goalposts: the left forearm swings through 90°, the right through 60°")
        // External rotation: elbows at the sides at a right angle, forearms from forward out to the side (60°).
        s = record(seconds: 11.5) { t in
            var q = Pose(); let p = pulse(t, start: 2, cycle: 2.6, cycles: 3)
            q.raise = [3, 3]; q.elbow = [90, 90]; q.forearmNinety = V(1, 0, 0); q.turn = [60 * p, 60 * p]; return q
        }
        r = measure(s, "deskbreak_external_rotation", w, duration: 11.5)!
        check(near(r.measures[0].first, 60, 2) && near(r.measures[0].second, 60, 2), "external rotation at the side: 60° each")
        // The forearm of a straight arm shows no turn: no number rather than a guess.
        s = record(seconds: 11.5) { t in var q = Pose(); q.raise = [90, 90]; q.elbow = [10, 10]; q.turn = [90 * pulse(t, start: 2, cycle: 2.6, cycles: 3), 0]; return q }
        r = measure(s, "deskbreak_goalpost_rotation", w, duration: 11.5)!
        check(r.measures[0].first == nil && r.measures[0].second == nil && !r.measures[0].clear, "a straight arm shows no shoulder turn: no value is given")
        // Shoulder press: the raise and the elbows together.
        s = record(seconds: 11.5) { t in
            var q = Pose(); let p = pulse(t, start: 2, cycle: 2.6, cycles: 3)
            q.raise = [80 + 85 * p, 80 + 85 * p]; q.elbow = [90 - 80 * p, 90 - 80 * p]; return q
        }
        r = measure(s, "deskbreak_chair_shoulder_press", w, duration: 11.5)!
        check(r.measures.map(\.kind) == [.armRaise, .elbowBend] && near(r.measures[0].first, 165, 2) && near(r.measures[1].first, 90, 2),
              "shoulder press: the arms to 165°, the elbows from 90°")
    }

    static func shoulders() {
        let w = window(start: 2, cycle: 2.2, cycles: 4)
        let s = record(seconds: 12) { t in var q = Pose(); let p = pulse(t, start: 2, cycle: 2.2, cycles: 4); q.lift = [0.05 * p, 0.03 * p]; return q }
        let r = measure(s, "deskbreak_shoulder_shrugs", w, duration: 12)!
        check(r.measures[0].kind == .shoulderLift && near(r.measures[0].first, 5, 0.3) && near(r.measures[0].second, 3, 0.3) && r.measures[0].clear,
              "shrugs: the left shoulder 5 cm up, the right 3 cm")
        check(r.measures[0].each.count == 4, "four demonstrations, four pairs of values")
    }

    // MARK: the trunk

    static func trunk() {
        // Hip hinge: 30° forward, nothing back.
        var w = window(start: 2, cycle: 2.2, cycles: 3)
        var s = record(seconds: 10) { t in var q = Pose(); q.lean = 30 * pulse(t, start: 2, cycle: 2.2, cycles: 3); return q }
        var r = measure(s, "deskbreak_chair_hip_hinge", w, duration: 10)!
        check(r.measures[0].kind == .trunkLean && near(r.measures[0].first, 30, 1) && near(r.measures[0].second, 0, 1), "hip hinge: 30° forward, none back")
        // Back extension: 18° back.
        s = record(seconds: 10) { t in var q = Pose(); q.lean = -18 * pulse(t, start: 2, cycle: 2.2, cycles: 3); return q }
        r = measure(s, "deskbreak_chair_back_extension", w, duration: 10)!
        check(near(r.measures[0].second, 18, 1) && near(r.measures[0].first, 0, 1), "back extension: 18° back")
        // Side bend: 20° to each side.
        w = window(start: 2, cycle: 7.8, cycles: 2)
        s = record(seconds: 19) { t in var q = Pose(); q.bend = wave(t, start: 2, cycle: 7.8, cycles: 2, up: 20, down: 20); return q }
        r = measure(s, "deskbreak_chair_side_bend", w, duration: 19, kinds: [.trunkBend])!
        check(near(r.measures[0].first, 20, 1) && near(r.measures[0].second, 20, 1), "side bend: 20° to the left and to the right")
        // Twist: the shoulders 45° each way against the hips, the head going with them.
        s = record(seconds: 19) { t in var q = Pose(); q.twist = wave(t, start: 2, cycle: 7.8, cycles: 2, up: 45, down: 45); return q }
        r = measure(s, "deskbreak_chair_twist", w, duration: 19)!
        check(r.measures.map(\.kind) == [.trunkTwist, .headTurn] && near(r.measures[0].first, 45, 1.5) && near(r.measures[0].second, 45, 1.5),
              "seated twist: 45° to each side")
        check(!r.measures[1].clear, "…and the head, going with the shoulders, shows no turn of its own")
        // A lean while the head turns: each is its own measure.
        s = record(seconds: 19) { t in
            var q = Pose(); q.lean = 12; q.yaw = wave(t, start: 2, cycle: 7.8, cycles: 2, up: 50, down: 50); return q
        }
        r = measure(s, "deskbreak_chair_twist", w, duration: 19, kinds: [.headTurn, .trunkLean])!
        check(near(r.measures[0].first, 50, 1) && !r.measures[1].clear, "the head's turn is read on the trunk as it is, leaning or not")
    }

    // MARK: cameras and people that are not square to each other

    static func cameras() {
        let w = window(start: 2, cycle: 6, cycles: 3)
        func turn(_ c: Camera) -> ExerciseMeasureResult {
            let s = record(seconds: 21.5, camera: c) { t in var q = Pose(); q.yaw = wave(t, start: 2, cycle: 6, cycles: 3, up: 60, down: 50); return q }
            return measure(s, "deskbreak_neck_rotation", w, duration: 21.5)!.measures[0]
        }
        var c = Camera(); c.tilt = 20
        check(near(turn(c).first, 60, 1) && near(turn(c).second, 50, 1), "the phone leaning back 20°: the same angles")
        c = Camera(); c.roll = 8; c.pan = 15; c.sideways = 0.4; c.distance = 1.1
        check(near(turn(c).first, 60, 1) && near(turn(c).second, 50, 1), "rolled, turned, off to one side and close (1.1 m): the same angles")
        c = Camera(); c.bodyYaw = 30; c.tilt = 10
        check(near(turn(c).first, 60, 1) && near(turn(c).second, 50, 1), "the person standing 30° away from facing the camera: the same angles")
        // The trunk's lean with a leaning phone: read against the person's own start position, not the picture's up.
        c = Camera(); c.tilt = 25; c.bodyYaw = -20
        let wl = window(start: 2, cycle: 2.2, cycles: 3)
        var s = record(seconds: 10, camera: c) { t in var q = Pose(); q.lean = 30 * pulse(t, start: 2, cycle: 2.2, cycles: 3); return q }
        var r = measure(s, "deskbreak_chair_hip_hinge", wl, duration: 10)!
        check(near(r.measures[0].first, 30, 1) && near(r.measures[0].second, 0, 1), "a hip hinge filmed by a leaning phone from the side: 30° forward")
        // The arms too.
        s = record(seconds: 11.5, camera: c) { t in var q = Pose(); let p = pulse(t, start: 2, cycle: 2.6, cycles: 3); q.raise = [8 + 82 * p, 8 + 42 * p]; return q }
        r = measure(s, "deskbreak_lateral_raise", window(start: 2, cycle: 2.6, cycles: 3), duration: 11.5)!
        check(near(r.measures[0].first, 90, 1.5) && near(r.measures[0].second, 50, 1.5), "…and a raise: 90° and 50°")
    }

    // MARK: noise, missing frames, the pace, the lag

    static func robustness() {
        let w = window(start: 2, cycle: 6, cycles: 3)
        func turning(_ t: Double) -> Pose { var q = Pose(); q.yaw = wave(t, start: 2, cycle: 6, cycles: 3, up: 60, down: 60); return q }
        // Keypoint noise of 6 mm on every coordinate (a head is 15 cm wide: that is a lot).
        var worst = 0.0
        for seed in 1...8 {
            let r = measure(record(seconds: 21.5, noise: 0.006, seed: UInt64(seed), turning), "deskbreak_neck_rotation", w, duration: 21.5)!.measures[0]
            worst = max(worst, abs((r.first ?? 0) - 60), abs((r.second ?? 0) - 60))
        }
        check(worst < 5, "6 mm of keypoint noise: the turn within 5° over eight recordings (worst \(String(format: "%.1f", worst))°)")
        // A third of the frames missing, at random.
        var r = measure(record(seconds: 21.5, missing: 0.33, seed: 3, turning), "deskbreak_neck_rotation", w, duration: 21.5)!
        check(near(r.measures[0].first, 60, 2.5) && near(r.measures[0].second, 60, 2.5) && r.tracked < 0.8 && r.tracked > 0.55,
              "a third of the frames missing: the turn within 2.5°, and the tracked share says so")
        // The person out of the picture for the whole second demonstration: that one has no value, the others decide.
        r = measure(record(seconds: 21.5, hide: { $0 > 8.2 && $0 < 14.6 }, turning), "deskbreak_neck_rotation", w, duration: 21.5)!
        check(r.measures[0].each[1].first == nil && r.measures[0].each[1].second == nil && near(r.measures[0].first, 60, 1) && r.measures[0].each[0].first != nil,
              "out of the picture for one demonstration: no value for it, the others give the video's")
        // Not tracked at all in the movement: no analysis.
        check(measure(record(seconds: 21.5, hide: { $0 > 1.5 }, turning), "deskbreak_neck_rotation", w, duration: 21.5) == nil,
              "never tracked during the exercise: no measures at all")
        // No start position tracked (the person came into the picture as the exercise began): the beginning stands in.
        r = measure(record(seconds: 21.5, hide: { $0 < 2.1 }, turning), "deskbreak_neck_rotation", w, duration: 21.5)!
        check(near(r.measures[0].first, 60, 3) && near(r.measures[0].second, 60, 3), "no start position before the exercise: its first moment stands in")
        // Following later (0.8 s) or with no lag at all.
        for lag in [0.0, 0.8] {
            let s = record(seconds: 22) { t in var q = Pose(); q.yaw = wave(t, start: 2, cycle: 6, cycles: 3, up: 60, down: 60, lag: lag); return q }
            let m = measure(s, "deskbreak_neck_rotation", w, duration: 22)!.measures[0]
            check(m.each.allSatisfy { near($0.first, 60, 1.5) && near($0.second, 60, 1.5) }, "following \(lag) s behind the figure: every demonstration is still read whole")
        }
        // The slower pace: each demonstration lasts longer, and is read over its own stretch.
        let slow = window(start: 2, cycle: 6, cycles: 3, rate: 0.7)
        let s = record(seconds: 29.5) { t in var q = Pose(); q.yaw = wave(t, start: 2, cycle: 6 / 0.7, cycles: 3, up: 55, down: 35); return q }
        r = measure(s, "deskbreak_neck_rotation", slow, duration: 29.5)!
        check(r.measures[0].each.count == 3 && r.measures[0].each.allSatisfy { near($0.first, 55, 1) && near($0.second, 35, 1) }, "slower pace: three longer demonstrations")
        // A record written before the demonstrations' timing was kept: the window as a whole.
        let plain = MovementWindow(start: 2, end: 20, clock: "exact")
        r = measure(record(seconds: 21.5, turning), "deskbreak_neck_rotation", plain, duration: 21.5)!
        check(r.demonstrations == 1 && r.measures[0].each.count == 1 && near(r.measures[0].first, 60, 1) && near(r.measures[0].second, 60, 1),
              "an earlier record (no timing of the demonstrations): one value for the whole movement")
        // A faster analysis rate changes nothing.
        r = measure(record(seconds: 21.5, fps: 30, turning), "deskbreak_neck_rotation", w, duration: 21.5)!
        check(near(r.measures[0].first, 60, 1) && near(r.measures[0].second, 60, 1), "30 analysed frames a second: the same")
        // A quick movement (punches, 0.9 s each) at 15 frames a second keeps most of its range.
        let wp = window(start: 2, cycle: 0.9, cycles: 6)
        let p = record(seconds: 9) { t in var q = Pose(); q.plane = [0, 0]; q.raise = [40, 40]; q.elbow = [130 - 120 * pulse(t, start: 2, cycle: 0.9, cycles: 6), 130]; return q }
        r = measure(p, "deskbreak_chair_punches", wp, duration: 9)!
        check(near(r.measures[0].first, 130, 3), "quick punches: the elbow's bend is still read (±3°)")
        // Nothing for an exercise without measures, a video without a window, or two frames.
        check(measure(record(seconds: 21.5, turning), "a_new_exercise", w, duration: 21.5) == nil, "an exercise the table does not know: no analysis")
        check(ExerciseMovementAnalyzer.analyse(record(seconds: 21.5, turning), exerciseID: "deskbreak_neck_rotation", windows: [], duration: 21.5) == nil,
              "a video without a labelled movement: no analysis")
    }

    // MARK: the labels of a video's time

    static func labels() {
        let w = window(start: 2.4, cycle: 6, cycles: 3)
        var l = ExerciseMovementAnalyzer.labels(windows: [w], duration: 21.4)
        check(l.map(\.kind) == [.leadIn, .demonstration(1), .demonstration(2), .demonstration(3), .tail], "a video's time: lead-in, three demonstrations, tail")
        check(near(l[0].end, 2.4, 1e-9) && near(l[1].start, 2.4, 1e-9) && near(l[1].end, 8.4, 1e-9) && near(l[3].end, 20.4, 1e-9) && near(l[4].end, 21.4, 1e-9),
              "…each from when to when, without gaps")
        check(zip(l, l.dropFirst()).allSatisfy { near($0.end, $1.start, 1e-9) }, "every second of the video has one label")
        l = ExerciseMovementAnalyzer.labels(windows: [MovementWindow(start: 1.5, end: 19.5, clock: "exact")], duration: 20.5)
        check(l.map(\.kind) == [.leadIn, .movement, .tail], "an earlier record: lead-in, the movement, tail")
        // Paused in the second demonstration: the file ends there.
        var paused = window(start: 2, cycle: 6, cycles: 3)
        paused.end = 10.5
        l = ExerciseMovementAnalyzer.labels(windows: [paused], duration: 11.5)
        check(l.map(\.kind) == [.leadIn, .demonstration(1), .demonstration(2), .tail] && near(l[2].end, 10.5, 1e-9), "paused in the second demonstration: the part that played")
        // The file after a pause: it goes on in the second demonstration.
        var resumed = window(start: 2.2, cycle: 6, cycles: 3)
        resumed.position = 8.5; resumed.end = 2.2 + 9.5
        l = ExerciseMovementAnalyzer.labels(windows: [resumed], duration: 12.7)
        check(l.map(\.kind) == [.leadIn, .demonstration(2), .demonstration(3), .tail] && near(l[1].end, 2.2 + 3.5, 1e-9), "resumed: the rest of the second, then the third")
        // A window still open, or longer than the file: cut at the file's end.
        var open = window(start: 2, cycle: 6, cycles: 3)
        open.end = nil
        l = ExerciseMovementAnalyzer.labels(windows: [open], duration: 9)
        check(l.map(\.kind) == [.leadIn, .demonstration(1), .demonstration(2)] && near(l[2].end, 9, 1e-9), "a window still open ends with the file")
        check(ExerciseMovementAnalyzer.labels(windows: [], duration: 10).isEmpty, "no window, no labels")
        // The analysis returns the same labels and, for the review, the signals.
        let s = record(seconds: 21.5) { t in var q = Pose(); q.yaw = wave(t, start: 2, cycle: 6, cycles: 3, up: 60, down: 60); return q }
        let a = ExerciseMovementAnalyzer.analyse(s, exerciseID: "deskbreak_levator_stretch", windows: [window(start: 2, cycle: 6, cycles: 3)], duration: 21.5)!
        check(a.labels.count == 5 && a.tracks.map(\.kind) == [.headTurn, .headNod] && a.tracks[0].first.count == s.count && a.tracks[0].second == nil,
              "the analysis carries the labels and one curve per measure")
        let peak = a.tracks[0].first.filter(\.isFinite).max() ?? 0
        check(near(peak, 60, 1) && abs(a.tracks[0].first[5]) < 0.5, "the curve is zero at the start position and reaches the angle")
        let arms = ExerciseMovementAnalyzer.analyse(s, exerciseID: "deskbreak_lateral_raise", windows: [window(start: 2, cycle: 6, cycles: 3)], duration: 21.5)!
        check(arms.tracks[0].second?.count == s.count, "two curves for the arms")
    }

    // MARK: by video and by day

    static func trends() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        func at(_ d: Int, _ h: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h))! }
        func video(_ ex: String, _ date: Date, _ first: Double?, _ second: Double?, clear: Bool = true,
                   kind: ExerciseMeasureKind = .headTurn, more: [ExerciseMeasureResult] = []) -> ExerciseTrendSample {
            let m = ExerciseMeasureResult(kind: kind, first: first, second: second, each: [], clear: clear)
            return ExerciseTrendSample(id: UUID(), date: date,
                                       summary: ExerciseMeasureSummary(exerciseID: ex, measures: [m] + more, tracked: 1, demonstrations: 3, seconds: 18, source: "instanthmr-3d"))
        }
        let turn = "deskbreak_chair_neck_turn", raise = "deskbreak_chair_front_raise", stretch = "deskbreak_levator_stretch"
        let a = video(turn, at(20, 9), 50, 44), b = video(turn, at(20, 17), 54, 48), c = video(turn, at(22, 10), 58, 47)
        let d = video(turn, at(25, 10), 61, 52), unclear = video(turn, at(23, 10), 3, 2, clear: false)
        let r1 = video(raise, at(21, 9), 88, 70, kind: .armRaise), r2 = video(raise, at(26, 9), 95, 82, kind: .armRaise)
        let nothing = ExerciseTrendSample(id: UUID(), date: at(24, 9),
                                          summary: ExerciseMeasureSummary(exerciseID: turn, measures: [], tracked: 0, demonstrations: 0, seconds: 0, source: "instanthmr-3d"))
        let two = video(stretch, at(19, 9), 30, 31, more: [ExerciseMeasureResult(kind: .headNod, first: 2, second: 28, each: [], clear: true)])
        let all = [d, r2, a, unclear, c, nothing, b, r1, two]

        let choices = ExerciseTrend.choices(all, calendar: cal)
        check(choices.map(\.exerciseID) == [raise, turn, stretch], "the exercises with analysed videos, the most recently filmed first")
        check(choices[1].videos == 4 && choices[1].days == 3, "a video without a clear movement does not count as one of an exercise's videos")
        check(ExerciseTrend.kinds(all, exerciseID: stretch) == [.headTurn, .headNod] && ExerciseTrend.kinds(all, exerciseID: turn) == [.headTurn]
              && ExerciseTrend.kinds(all, exerciseID: "deskbreak_neck_nod").isEmpty, "the measures an exercise's videos carry, its main one first")

        var t = ExerciseTrend(all, exerciseID: turn, kind: .headTurn, byDay: false, calendar: cal)
        check(t.points.map(\.first) == [50, 54, 58, 61] && t.points.map(\.videos) == [[a.id], [b.id], [c.id], [d.id]] && t.unclear == 2,
              "each video a point, in order of date; the unclear one and the one without measures are left out and counted")
        check(t.change.first == 11 && t.change.second == 8, "from the first point to the last: +11° to the left, +8° to the right")
        t = ExerciseTrend(all, exerciseID: turn, kind: .headTurn, byDay: true, calendar: cal)
        check(t.points.count == 3 && t.points[0].first == 52 && t.points[0].second == 46 && t.points[0].videos == [a.id, b.id],
              "each day a point: the mean of that day's videos, which stay behind it")
        check(t.points[0].date == at(20, 12) && t.change.first == 9 && t.change.second == 6, "a day is drawn at its noon; the change is between the first and the last day")
        check(t.top == 61 && t.nearest(to: at(23, 20))?.videos == [c.id] && t.nearest(to: at(24, 13))?.videos == [d.id], "the chart's top and the point nearest a date")
        // Another exercise's videos never share a line; a measure of another kind neither.
        t = ExerciseTrend(all, exerciseID: raise, kind: .armRaise, byDay: true, calendar: cal)
        check(t.points.map(\.first) == [88, 95] && t.change.second == 12, "another exercise has its own line")
        check(ExerciseTrend(all, exerciseID: raise, kind: .headTurn, byDay: true, calendar: cal).points.isEmpty, "…and only its own measures")
        // One point: no change is claimed. A value missing on one side: the other still draws.
        t = ExerciseTrend([a], exerciseID: turn, kind: .headTurn, byDay: true, calendar: cal)
        check(t.points.count == 1 && t.change.first == nil && t.change.second == nil, "one point: no change")
        t = ExerciseTrend([video(turn, at(20, 9), 50, nil), video(turn, at(21, 9), 55, nil), video(turn, at(22, 9), nil, 40)], exerciseID: turn, kind: .headTurn, byDay: false, calendar: cal)
        check(t.points.count == 3 && t.change.first == 5 && t.change.second == nil, "a value missing on one side: the change of the other, none claimed for a single value")
        check(ExerciseTrend([], exerciseID: turn, kind: .headTurn, byDay: true, calendar: cal).points.isEmpty && ExerciseTrend.choices([], calendar: cal).isEmpty, "no videos, no trend")
    }

    // MARK: what is kept with the video

    static func summary() throws {
        let w = window(start: 2, cycle: 6, cycles: 3)
        let s = record(seconds: 21.5) { t in var q = Pose(); q.yaw = wave(t, start: 2, cycle: 6, cycles: 3, up: 61.26, down: 58.74); return q }
        let r = measure(s, "deskbreak_neck_rotation", w, duration: 21.5)!
        let data = try JSONEncoder().encode(r)
        let again = try JSONDecoder().decode(ExerciseMeasureSummary.self, from: data)
        check(again == r, "the summary round-trips")
        check(data.count < 600, "a few hundred bytes per video (\(data.count))")
        check(r.version == ExerciseMeasureSummary.currentVersion && r.source == "instanthmr-3d" && r.primary?.kind == .headTurn, "its version, its source, its main measure")
        let v = r.measures[0].first ?? 0
        check(abs(v * 10 - (v * 10).rounded()) < 1e-9, "values are kept to a tenth")
    }
}
