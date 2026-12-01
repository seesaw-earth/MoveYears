// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The setup check's advice (Live/SetupAdvisor.swift), checked without a camera: what the whole body, a seated
// upper-body exercise (at a table, the hips and feet hidden, the phone leaning) and the hand tests each need.
import Foundation

enum SetupChecks {
    static func check(_ ok: Bool, _ what: String) {
        precondition(ok, what)
        print("  ✓", what)
    }

    /// A person facing the phone, in picture heights (portrait 9:16, x scaled by the aspect), only the joints given.
    static func pose(_ joints: [Int: (Double, Double)], aspect: Double = 9.0 / 16) -> [Vec2] {
        (0..<LJ.count).map { i in joints[i].map { Vec2($0.0 * aspect, $0.1) } ?? Vec2(.nan, .nan) }
    }

    static func run() {
        let aspect = 9.0 / 16
        // Standing, head to toe, centred.
        let standing = pose([LJ.nose: (0.5, 0.15), LJ.lShoulder: (0.58, 0.25), LJ.rShoulder: (0.42, 0.25), LJ.lHip: (0.56, 0.5),
                             LJ.rHip: (0.44, 0.5), LJ.lWrist: (0.62, 0.5), LJ.rWrist: (0.38, 0.5), LJ.lAnkle: (0.55, 0.85), LJ.rAnkle: (0.45, 0.85)])
        // At a table: head, shoulders and hands, nothing below the chest (the table hides it).
        let atTable = pose([LJ.nose: (0.5, 0.3), LJ.lShoulder: (0.66, 0.48), LJ.rShoulder: (0.34, 0.48),
                            LJ.lWrist: (0.7, 0.75), LJ.rWrist: (0.3, 0.75)])
        let leaning = DeviceTiltReading(roll: 12, lean: 35, sideways: false)
        func evaluate(_ points: [Vec2]?, _ need: SetupNeed, tilt: DeviceTiltReading? = nil) -> SetupReport {
            SetupAdvisor.evaluate(.init(points: points, aspect: aspect, light: SetupLight(mean: 0.5, blownOut: 0, inside: 0.5, outside: 0.5),
                                        fieldOfView: 106, tilt: tilt, need: need, heightM: 1.65))
        }
        let kinds = { (r: SetupReport) in Set(r.issues.map(\.kind)) }

        let whole = evaluate(standing, .wholeBody)
        check(whole.personFound && whole.isGood && whole.issues.isEmpty, "the whole body, head to toe: good")
        let tableWhole = evaluate(atTable, .wholeBody)
        check(!tableWhole.personFound && kinds(tableWhole).contains(.noPerson), "at a table, for a standing exercise: not enough of the body (no hips)")

        let upper = evaluate(atTable, .upperBody)
        check(upper.personFound && upper.isGood, "at a table, for an upper-body exercise: good — no hips, legs or feet needed")
        check(!kinds(upper).contains(.feetCut) && !kinds(upper).contains(.tooClose), "…and nothing about the feet")
        let upperTilted = evaluate(atTable, .upperBody, tilt: leaning)
        check(!kinds(upperTilted).contains(.tilted) && !kinds(upperTilted).contains(.leaning) && upperTilted.isGood,
              "the phone leaning on the table, a little crooked: nothing said for an upper-body exercise")
        let wholeTilted = evaluate(standing, .wholeBody, tilt: leaning)
        check(kinds(wholeTilted).isSuperset(of: [.tilted, .leaning]) && wholeTilted.isGood,
              "…but said (as worth fixing, not blocking) when the whole body and the floor matter")
        check(kinds(evaluate(atTable, .upperBody, tilt: DeviceTiltReading(roll: 0, lean: 80, sideways: false))).contains(.phoneFlat),
              "a phone lying flat is still said, whatever the exercise")

        let headCut = pose([LJ.nose: (0.5, 0.02), LJ.lShoulder: (0.66, 0.2), LJ.rShoulder: (0.34, 0.2), LJ.lWrist: (0.7, 0.5), LJ.rWrist: (0.3, 0.5)])
        let cut = evaluate(headCut, .upperBody)
        check(cut.top?.kind == .headCut && !cut.isGood, "upper body: the head cut off must be fixed (the neck exercises need it)")
        let far = pose([LJ.nose: (0.5, 0.4), LJ.lShoulder: (0.54, 0.45), LJ.rShoulder: (0.46, 0.45), LJ.lWrist: (0.55, 0.55), LJ.rWrist: (0.45, 0.55)])
        let farReport = evaluate(far, .upperBody)
        check(farReport.top?.kind == .tooFar && farReport.isGood, "upper body far away: 'a bit far', not blocking")
        let near = pose([LJ.nose: (0.5, 0.2), LJ.lShoulder: (0.95, 0.6), LJ.rShoulder: (0.05, 0.6)])
        check(evaluate(near, .upperBody).top?.kind == .tooClose, "upper body very close: move back, so raised hands fit")
        check(evaluate(nil, .upperBody).top?.advice.contains("table") == true, "nobody yet: sit in front of the phone; a table is fine")
        if let d = upper.idealDistance, let w = whole.idealDistance {
            check(d < w && d > 0.4 && d < 1.2, "the upper body's distance is about a metre at most, closer than the whole body's (\(String(format: "%.2f", d)) m)")
        } else {
            check(false, "distances are estimated")
        }
        let hands = evaluate(atTable, .hands)
        check(hands.personFound == false, "the hand tests keep their own rule (the torso from the hips)")
    }
}
