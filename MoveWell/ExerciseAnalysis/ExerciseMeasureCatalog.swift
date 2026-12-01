// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// What is measured in a recorded exercise's video, exercise by exercise (2026-11-27). Foundation only; checked on
// Linux (Checks/linux/exercise_measures_main.swift).
//
// A recorded exercise's video is labelled by the session that filmed it: which exercise, when it ran in the file, and
// when each demonstration played (Models/ExerciseRecord.swift). Knowing the exercise says what to look at — the head's
// turn for a neck rotation, the arm's height for a raise, the trunk's lean for a hinge — instead of the same general
// figures for every video. This file is that table: for each exercise of the library, one or two measures.
//
// Every measure has two values, so that the two halves of a movement can be compared:
//   - a movement to both sides of the start position (the head's turn, nod and tilt, the trunk's lean, bend and twist,
//     the head's glide): how far to one side and how far to the other, from the start position of that video;
//   - a movement of both arms (raise, bend, turn, lift): the left one and the right one.
// Angles are in degrees, the two small translations (the chin tuck's glide, the shrug's lift) in centimetres.
//
// These are video estimates from InstantHMR's 3D keypoints: experimental, not validated against a goniometer or a
// motion-capture system, and not range-of-motion measurements in the clinical sense. They describe one video. They are
// never scored, never compared with a norm, never used to choose or to change an exercise, and are not in the report
// for the doctor. A number is shown only when the person was tracked through enough of the movement.

import Foundation

/// A measure of a movement.
enum ExerciseMeasureKind: String, Codable, CaseIterable, Sendable {
    /// The head turned to the left and to the right of the trunk (rotation).
    case headTurn
    /// The head tipped up and down (extension and flexion).
    case headNod
    /// The head tilted towards the left and the right shoulder (side bending).
    case headTilt
    /// The head glided forward and back over the shoulders (the chin tuck), in centimetres.
    case headGlide
    /// Each upper arm's height: its angle from hanging beside the trunk (0°) to overhead (180°).
    case armRaise
    /// Each upper arm drawn back behind the trunk.
    case armBack
    /// Each elbow's bend, from straight (0°).
    case elbowBend
    /// Each forearm's swing about its upper arm (the shoulder's rotation with a bent elbow).
    case shoulderTurn
    /// Each shoulder's lift towards the ear, in centimetres.
    case shoulderLift
    /// The trunk leaning forward and back.
    case trunkLean
    /// The trunk bending to the left and to the right.
    case trunkBend
    /// The shoulders turning against the hips, to the left and to the right.
    case trunkTwist

    enum Unit: String, Codable, Sendable { case degrees, centimetres }

    /// The two values of a measure: the two sides of the start position, or the two arms.
    enum Pair: Sendable {
        /// Towards the person's left, towards their right.
        case leftRight
        case upDown
        case forwardBack
        /// The left arm, the right arm.
        case arms
    }

    var unit: Unit {
        switch self {
        case .headGlide, .shoulderLift: return .centimetres
        default: return .degrees
        }
    }

    var pair: Pair {
        switch self {
        case .headTurn, .headTilt, .trunkBend, .trunkTwist: return .leftRight
        case .headNod: return .upDown
        case .headGlide, .trunkLean: return .forwardBack
        case .armRaise, .armBack, .elbowBend, .shoulderTurn, .shoulderLift: return .arms
        }
    }

    /// Both arms: one signal each. Otherwise one signal, read to both sides of the start position.
    var twoSided: Bool { pair == .arms }

    /// A movement smaller than this (the larger of the two values) is not told apart from the tracking's own
    /// jitter: the measure then says that no clear movement was seen, not a small number.
    var floor: Double { unit == .degrees ? 5 : 1 }
}

/// The measures of a video's exercise as kept with the video: a few numbers, for the review and the trends.
struct ExerciseMeasureSummary: Codable, Hashable, Sendable {
    static let currentVersion = 1
    var version = ExerciseMeasureSummary.currentVersion
    /// motions.json's ID of the exercise.
    var exerciseID: String
    var measures: [ExerciseMeasureResult]
    /// Share of the movement's video frames in which the person was tracked (0…1).
    var tracked: Double
    /// Demonstrations of the exercise the measures cover.
    var demonstrations: Int
    /// Seconds of movement analysed.
    var seconds: Double
    /// "instanthmr-3d".
    var source: String

    /// The exercise's first measure with a clear movement (the one the trends draw).
    var primary: ExerciseMeasureResult? { measures.first }
}

/// One measure of one video.
struct ExerciseMeasureResult: Codable, Hashable, Sendable {
    var kind: ExerciseMeasureKind
    /// The typical value over the demonstrations (their median): to the left / up / forward, or the left arm.
    var first: Double?
    /// To the right / down / back, or the right arm.
    var second: Double?
    /// The same two values demonstration by demonstration, in order (nil where the person was not tracked).
    var each: [ExerciseMeasurePair]
    /// The movement was large enough to tell from the tracking's jitter.
    var clear: Bool
    /// The smoothed signal's own jitter in this video (a standard deviation, in the measure's unit): how finely the
    /// tracking could read this movement. Nil when it could not be estimated.
    var jitter: Double?

    /// Both values together: the whole sweep from one side to the other (nil for the two arms, which are not added).
    var sweep: Double? {
        guard !kind.twoSided, let first, let second else { return nil }
        return first + second
    }
}

struct ExerciseMeasurePair: Codable, Hashable, Sendable {
    /// The demonstration's number, from 1.
    var number: Int
    var first: Double?
    var second: Double?
}

/// Which measures go with which exercise of the library (motions.json IDs). The first is the exercise's main one.
enum ExerciseMeasureCatalog {
    static let table: [String: [ExerciseMeasureKind]] = [
        // Neck
        "deskbreak_neck_rotation": [.headTurn],
        "deskbreak_chair_neck_turn": [.headTurn],
        "deskbreak_neck_nod": [.headNod],
        "deskbreak_chair_neck_nod": [.headNod],
        "deskbreak_neck_side_tilt": [.headTilt],
        "deskbreak_chair_neck_tilt": [.headTilt],
        "deskbreak_chin_tuck": [.headGlide, .headNod],
        "deskbreak_chair_chin_tuck": [.headGlide, .headNod],
        "deskbreak_neck_half_circle": [.headTilt, .headNod],
        "deskbreak_levator_stretch": [.headTurn, .headNod],
        // Arms raised
        "deskbreak_front_raise": [.armRaise],
        "deskbreak_chair_front_raise": [.armRaise],
        "deskbreak_lateral_raise": [.armRaise],
        "deskbreak_chair_lateral_raise": [.armRaise],
        "deskbreak_y_raise": [.armRaise],
        "deskbreak_t_raise": [.armRaise],
        "deskbreak_w_squeeze": [.armRaise],
        "deskbreak_chair_w_squeeze": [.armRaise],
        "deskbreak_arm_circles_small": [.armRaise],
        "deskbreak_chair_arm_circles": [.armRaise],
        "deskbreak_chair_breathing_arms": [.armRaise],
        "deskbreak_overhead_reach": [.armRaise, .trunkBend],
        "deskbreak_chair_overhead_reach": [.armRaise, .trunkBend],
        "deskbreak_chair_reach_up_stretch": [.armRaise],
        "deskbreak_standing_snow_angel": [.armRaise, .elbowBend],
        "deskbreak_arms_back_chest_stretch": [.armRaise, .armBack],
        "deskbreak_chair_shoulder_press": [.armRaise, .elbowBend],
        "deskbreak_chair_overhead_punches": [.armRaise, .elbowBend],
        // Elbows
        "deskbreak_biceps_curl": [.elbowBend],
        "deskbreak_chair_biceps_curl": [.elbowBend],
        "deskbreak_chair_hands_to_shoulders": [.elbowBend, .armRaise],
        "deskbreak_chair_punches": [.elbowBend],
        "deskbreak_chair_rowing": [.elbowBend, .armBack],
        "deskbreak_chair_upper_back_stretch": [.elbowBend, .armRaise],
        // Shoulders
        "deskbreak_shoulder_shrugs": [.shoulderLift],
        "deskbreak_chair_shoulder_shrugs": [.shoulderLift],
        "deskbreak_shoulder_rolls_back": [.shoulderLift],
        "deskbreak_shoulder_rolls_forward": [.shoulderLift],
        "deskbreak_chair_shoulder_rolls": [.shoulderLift],
        "deskbreak_scapular_squeeze": [.armBack],
        "deskbreak_chair_scapular_squeeze": [.armBack],
        "deskbreak_goalpost_rotation": [.shoulderTurn],
        "deskbreak_external_rotation": [.shoulderTurn],
        // Trunk
        "deskbreak_chair_cat_cow": [.trunkLean, .headNod],
        "deskbreak_chair_hip_hinge": [.trunkLean],
        "deskbreak_chair_back_extension": [.trunkLean],
        "deskbreak_chair_torso_circles": [.trunkBend, .trunkLean],
        "deskbreak_chair_side_bend": [.trunkBend, .armRaise],
        "deskbreak_chair_twist": [.trunkTwist, .headTurn],
        "deskbreak_chair_reach_across": [.trunkTwist, .armRaise],
    ]

    /// The measures of an exercise (none for one the table does not know: a library update's new exercise).
    static func measures(for exerciseID: String) -> [ExerciseMeasureKind] { table[exerciseID] ?? [] }
}
