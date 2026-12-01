// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The exercise measures in words (ExerciseMeasureCatalog.swift): each measure's name, the names of its two values, and
// a value with its unit — in the app's language. Used by the review's movement card and by the trends.

import Foundation

enum ExerciseMeasureWords {
    static func title(_ kind: ExerciseMeasureKind) -> String {
        switch kind {
        case .headTurn: return tr("Head turn")
        case .headNod: return tr("Head nod")
        case .headTilt: return tr("Head tilt")
        case .headGlide: return tr("Head glide")
        case .armRaise: return tr("Arm raise")
        case .armBack: return tr("Arms drawn back")
        case .elbowBend: return tr("Elbow bend")
        case .shoulderTurn: return tr("Shoulder turn")
        case .shoulderLift: return tr("Shoulder lift")
        case .trunkLean: return tr("Trunk lean")
        case .trunkBend: return tr("Side bend")
        case .trunkTwist: return tr("Trunk twist")
        }
    }

    /// What the number is, in a line under the title.
    static func explanation(_ kind: ExerciseMeasureKind) -> String {
        switch kind {
        case .headTurn: return tr("How far the face turned to each side of the start position, against the shoulders.")
        case .headNod: return tr("How far the face tipped up and down from the start position.")
        case .headTilt: return tr("How far the head tilted towards each shoulder from the start position.")
        case .headGlide: return tr("How far the head moved forward and back over the shoulders.")
        case .armRaise: return tr("How high each upper arm was raised: 0° hanging beside the body, 90° level, 180° straight up.")
        case .armBack: return tr("How far each upper arm was drawn back behind the body.")
        case .elbowBend: return tr("How far each elbow was bent: 0° straight.")
        case .shoulderTurn: return tr("How far each forearm swung about its upper arm, with the elbow bent.")
        case .shoulderLift: return tr("How far each shoulder rose from the start position.")
        case .trunkLean: return tr("How far the trunk leaned forward and back from the start position.")
        case .trunkBend: return tr("How far the trunk bent to each side from the start position.")
        case .trunkTwist: return tr("How far the shoulders turned against the hips, to each side.")
        }
    }

    /// The names of a measure's two values.
    static func pair(_ kind: ExerciseMeasureKind) -> (first: String, second: String) {
        switch kind.pair {
        case .leftRight: return (tr("To the left"), tr("To the right"))
        case .upDown: return (tr("Up"), tr("Down"))
        case .forwardBack: return (tr("Forward"), tr("Back"))
        case .arms: return (tr("Left arm"), tr("Right arm"))
        }
    }

    /// "62°" or "4.5 cm".
    static func value(_ v: Double, _ kind: ExerciseMeasureKind) -> String {
        switch kind.unit {
        case .degrees: return "\(Int(v.rounded()))°"
        case .centimetres: return tr("%@ cm", L10n.number(v, digits: 1))
        }
    }

    /// A value or a dash.
    static func value(_ v: Double?, _ kind: ExerciseMeasureKind) -> String {
        v.map { value($0, kind) } ?? "–"
    }

    /// A change between two points: "+8°", "−1.5 cm", or "no change".
    static func change(_ d: Double, _ kind: ExerciseMeasureKind) -> String {
        let small = kind.unit == .degrees ? 0.5 : 0.05
        guard abs(d) >= small else { return tr("no change") }
        return (d > 0 ? "+" : "−") + value(abs(d), kind)
    }

    /// A stretch of the video's time, short enough for the label bar.
    static func label(_ kind: ExerciseTimeLabel.Kind) -> String {
        switch kind {
        case .leadIn: return tr("Get ready")
        case .demonstration(let n): return "\(n)"
        case .movement: return tr("Exercise")
        case .tail: return tr("End")
        }
    }

    /// The same, in full, for VoiceOver and the read-out.
    static func labelSpoken(_ kind: ExerciseTimeLabel.Kind) -> String {
        switch kind {
        case .leadIn: return tr("Before the exercise")
        case .demonstration(let n): return tr("Demonstration %lld", n)
        case .movement: return tr("The exercise")
        case .tail: return tr("After the exercise")
        }
    }
}
