// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The coach's words in Follow Along: for every exercise of the library, how the movement goes in one sentence (said
// with "Get ready", before it starts) and three short reminders said while it runs (FollowAlongEngine spaces them:
// one at the start of a demonstration, never over another cue) — the point of the movement that matters most, a
// reminder that belongs to its kind (necks: slowly; lifting: breathe out as you lift, no swinging; stretches: ease in,
// no bouncing; trunk: sit tall and breathe), and that it only goes as far as is comfortable.
//
// What these are, and are not:
//   · Written for MoveWell in the manner of public seated-exercise instructions for older adults (the NHS sitting
//     exercises: "as far as is comfortable", "keep your shoulders down", "breathe out as you raise your arms"), with a
//     picture for the movement where one helps ("as if holding a pencil between your shoulder blades": in a
//     systematic review of attentional focus in healthy older adults, an external focus did better than an internal
//     one in most of the studies — PMC10002377). Not reviewed by a physiotherapist yet: MOVEWELL_SPEC §2.5 lists
//     that as open.
//   · The same for everyone, and said whatever the person does: the app does not watch the movement to correct it.
//     Nothing here says "good", "well done", "wrong", counts the person's repetitions or tells them to push.
//   · One family of words per movement: the seated and the standing form of an exercise share them.
// Foundation only; checked in Checks/linux/exercise_main.swift (every library exercise has its words, no other ID has).

import Foundation

enum ExerciseCoach {
    static let settingKey = "exercise.followAlong.coach"
    /// On unless the person turned it off.
    static var enabled: Bool { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }

    /// A movement, whatever the position it is done in.
    enum Family: String, CaseIterable, Sendable {
        case neckTurn, neckNod, neckTilt, chinTuck, neckHalfCircle, levator
        case frontRaise, lateralRaise, curl, shoulderPress, rowing, punches, overheadPunches, yRaise, tRaise
        case shrugs, shoulderRolls, scapSqueeze, wSqueeze, armCircles, handsToShoulders, breathingArms, goalpost, snowAngel, externalRotation
        case overheadReach, fullStretch, upperBackStretch, chestStretch
        case catCow, hipHinge, backExtension, torsoCircles, sideBend, twist, reachAcross
    }

    /// The kind a movement belongs to, for the reminder its kind shares.
    enum Kind: Sendable { case neck, lifting, shoulders, stretch, trunk }

    static let families: [String: Family] = [
        "deskbreak_neck_rotation": .neckTurn, "deskbreak_chair_neck_turn": .neckTurn,
        "deskbreak_neck_nod": .neckNod, "deskbreak_chair_neck_nod": .neckNod,
        "deskbreak_chair_neck_tilt": .neckTilt, "deskbreak_neck_side_tilt": .neckTilt,
        "deskbreak_chair_chin_tuck": .chinTuck, "deskbreak_chin_tuck": .chinTuck,
        "deskbreak_neck_half_circle": .neckHalfCircle,
        "deskbreak_levator_stretch": .levator,
        "deskbreak_front_raise": .frontRaise, "deskbreak_chair_front_raise": .frontRaise,
        "deskbreak_lateral_raise": .lateralRaise, "deskbreak_chair_lateral_raise": .lateralRaise,
        "deskbreak_biceps_curl": .curl, "deskbreak_chair_biceps_curl": .curl,
        "deskbreak_chair_shoulder_press": .shoulderPress,
        "deskbreak_chair_rowing": .rowing,
        "deskbreak_chair_punches": .punches,
        "deskbreak_chair_overhead_punches": .overheadPunches,
        "deskbreak_y_raise": .yRaise,
        "deskbreak_t_raise": .tRaise,
        "deskbreak_chair_shoulder_shrugs": .shrugs, "deskbreak_shoulder_shrugs": .shrugs,
        "deskbreak_chair_shoulder_rolls": .shoulderRolls, "deskbreak_shoulder_rolls_back": .shoulderRolls, "deskbreak_shoulder_rolls_forward": .shoulderRolls,
        "deskbreak_chair_scapular_squeeze": .scapSqueeze, "deskbreak_scapular_squeeze": .scapSqueeze,
        "deskbreak_chair_w_squeeze": .wSqueeze, "deskbreak_w_squeeze": .wSqueeze,
        "deskbreak_chair_arm_circles": .armCircles, "deskbreak_arm_circles_small": .armCircles,
        "deskbreak_chair_hands_to_shoulders": .handsToShoulders,
        "deskbreak_chair_breathing_arms": .breathingArms,
        "deskbreak_goalpost_rotation": .goalpost,
        "deskbreak_standing_snow_angel": .snowAngel,
        "deskbreak_external_rotation": .externalRotation,
        "deskbreak_chair_overhead_reach": .overheadReach, "deskbreak_overhead_reach": .overheadReach,
        "deskbreak_chair_reach_up_stretch": .fullStretch,
        "deskbreak_chair_upper_back_stretch": .upperBackStretch,
        "deskbreak_arms_back_chest_stretch": .chestStretch,
        "deskbreak_chair_cat_cow": .catCow,
        "deskbreak_chair_hip_hinge": .hipHinge,
        "deskbreak_chair_back_extension": .backExtension,
        "deskbreak_chair_torso_circles": .torsoCircles,
        "deskbreak_chair_side_bend": .sideBend,
        "deskbreak_chair_twist": .twist,
        "deskbreak_chair_reach_across": .reachAcross,
    ]

    static func kind(_ f: Family) -> Kind {
        switch f {
        case .neckTurn, .neckNod, .neckTilt, .chinTuck, .neckHalfCircle: return .neck
        case .frontRaise, .lateralRaise, .curl, .shoulderPress, .rowing, .punches, .overheadPunches, .yRaise, .tRaise: return .lifting
        case .shrugs, .shoulderRolls, .scapSqueeze, .wSqueeze, .armCircles, .handsToShoulders, .breathingArms, .goalpost, .snowAngel, .externalRotation:
            return .shoulders
        case .levator, .overheadReach, .fullStretch, .upperBackStretch, .chestStretch: return .stretch
        case .catCow, .hipHinge, .backExtension, .torsoCircles, .sideBend, .twist, .reachAcross: return .trunk
        }
    }

    /// How the movement goes, in one sentence (nil: an exercise the coach has no words for).
    static func how(_ exerciseID: String) -> String? { families[exerciseID].map(how) }

    /// The reminders said while the exercise runs, in the order they are said.
    static func tips(_ exerciseID: String) -> [String] {
        guard let f = families[exerciseID] else { return [] }
        return [point(f), shared(kind(f)), comfort]
    }

    static var comfort: String { tr("Only as far as is comfortable. If anything hurts or you feel dizzy, stop and rest.") }

    static func shared(_ kind: Kind) -> String {
        switch kind {
        case .neck: return tr("Move slowly, and pause in the middle each time.")
        case .lifting: return tr("Breathe out as you lift and in as you lower. No swinging.")
        case .shoulders: return tr("Keep your neck long and your jaw loose, and breathe normally.")
        case .stretch: return tr("Ease into the stretch and keep breathing. No bouncing.")
        case .trunk: return tr("Sit tall, as if growing through the top of your head, and breathe normally.")
        }
    }

    static func how(_ f: Family) -> String {
        switch f {
        case .neckTurn: return tr("Turn your head slowly to look over one shoulder, come back to the middle, then turn to the other side.")
        case .neckNod: return tr("Lower your chin gently towards your chest, then lift your head back to level and look a little upwards.")
        case .neckTilt: return tr("Tip your ear gently towards one shoulder, come back to the middle, then tip to the other side.")
        case .chinTuck: return tr("Looking straight ahead, draw your chin straight back, as if making a double chin, then let it go.")
        case .neckHalfCircle: return tr("Lower your chin, then roll your head slowly from one shoulder across the front to the other, like a pendulum.")
        case .levator: return tr("Turn your head part-way to one side and look down towards that armpit until you feel a gentle stretch at the back of your neck; then the other side.")
        case .frontRaise: return tr("Raise your arms straight in front of you to shoulder height, then lower them slowly.")
        case .lateralRaise: return tr("Raise your arms out to the sides to shoulder height, like wings, then lower them slowly.")
        case .curl: return tr("With your elbows by your sides, bend them to bring your hands towards your shoulders, then lower slowly.")
        case .shoulderPress: return tr("Start with your hands by your shoulders, press them up overhead, then lower them slowly.")
        case .rowing: return tr("Reach both arms forward, then pull your elbows back past your sides, squeezing your shoulder blades together.")
        case .punches: return tr("Punch forward with one arm, then the other, in a steady rhythm.")
        case .overheadPunches: return tr("Punch up towards the ceiling with one arm, then the other, in a steady rhythm.")
        case .yRaise: return tr("Raise your arms up and out into a Y, then lower them slowly.")
        case .tRaise: return tr("Open your arms out to the sides into a T, drawing your shoulder blades together, then bring them back.")
        case .shrugs: return tr("Lift both shoulders straight up towards your ears, then let them drop all the way down.")
        case .shoulderRolls: return tr("Roll your shoulders in slow, full circles, the way the figure shows.")
        case .scapSqueeze: return tr("Draw your shoulder blades back and together, as if holding a pencil between them, then release.")
        case .wSqueeze: return tr("With your elbows bent and your hands up, like a W, draw your elbows back and down to bring your shoulder blades together, then release.")
        case .armCircles: return tr("Hold your arms out to the sides and draw small circles with your hands.")
        case .handsToShoulders: return tr("Bring your fingertips to your shoulders, then stretch your arms out again, the way the figure shows.")
        case .breathingArms: return tr("Breathe in as you lift your arms out and up; breathe out as you lower them, slowly.")
        case .goalpost: return tr("With your elbows out at shoulder height and bent like goalposts, turn your forearms down to level and back up.")
        case .snowAngel: return tr("With your arms by your sides, sweep them out and up overhead in a wide arc, and back down.")
        case .externalRotation: return tr("With your elbows bent and tucked into your sides, turn your forearms outwards, then back in.")
        case .overheadReach: return tr("Reach one arm up towards the ceiling, lengthen through that side, then lower it and change arms.")
        case .fullStretch: return tr("Reach both arms up overhead, lengthen your whole body upwards, then lower your arms slowly.")
        case .upperBackStretch: return tr("Clasp your hands, reach them forward and round your upper back, letting your shoulder blades spread apart.")
        case .chestStretch: return tr("Open your arms out and back, lift your chest until you feel a stretch across the front, then release.")
        case .catCow: return tr("Round your back gently and let your head follow, then lift your chest and lengthen your spine.")
        case .hipHinge: return tr("Keeping your back long, lean forward from your hips, then return to sitting tall.")
        case .backExtension: return tr("Sitting tall, lift your chest and lean back a little, then come back to upright.")
        case .torsoCircles: return tr("Circle your upper body slowly around your hips, the way the figure shows, keeping your seat on the chair.")
        case .sideBend: return tr("Slide one hand down towards the floor to bend sideways, come back to the middle, then bend to the other side.")
        case .twist: return tr("With your arms crossed over your chest, turn your upper body to one side, back to the middle, then to the other side.")
        case .reachAcross: return tr("Reach one arm across your body towards the opposite side, come back, then reach with the other arm.")
        }
    }

    /// The point of the movement that matters most.
    static func point(_ f: Family) -> String {
        switch f {
        case .neckTurn: return tr("Keep your shoulders facing forward; only your head turns.")
        case .neckNod: return tr("Look up only a little; do not drop your head back.")
        case .neckTilt: return tr("Keep both shoulders down: the ear goes towards the shoulder, not the shoulder to the ear.")
        case .chinTuck: return tr("Keep your eyes level: the chin slides back, it does not tip down.")
        case .neckHalfCircle: return tr("Stay in the front half; do not roll your head backwards.")
        case .levator: return tr("Let the weight of your head do the stretching; do not pull.")
        case .frontRaise: return tr("Stop at shoulder height, and keep your shoulders away from your ears.")
        case .lateralRaise: return tr("Lead with your elbows, and keep your shoulders down.")
        case .curl: return tr("Keep your elbows tucked in; only your forearms move.")
        case .shoulderPress: return tr("Press up only as high as is comfortable, without arching your back.")
        case .rowing: return tr("Lead with your elbows, and keep your chest lifted.")
        case .punches: return tr("Do not snap your elbows straight; stop just short.")
        case .overheadPunches: return tr("Keep your elbows soft at the top and your ribs down.")
        case .yRaise: return tr("Keep your shoulders down as your arms go up.")
        case .tRaise: return tr("Thumbs up, chest open, neck long.")
        case .shrugs: return tr("Straight up and straight down, and let go fully each time.")
        case .shoulderRolls: return tr("Make the circles big and slow, with your arms relaxed.")
        case .scapSqueeze: return tr("Keep your shoulders low while you squeeze, and your lower back still.")
        case .wSqueeze: return tr("Send your elbows towards your back pockets, and keep your ribs still.")
        case .armCircles: return tr("Keep the circles small and your shoulders down.")
        case .handsToShoulders: return tr("Move smoothly, and open your chest as your arms go out.")
        case .breathingArms: return tr("Let your breathing set the pace: the arms follow the breath.")
        case .goalpost: return tr("Keep your elbows at the same height; only your forearms turn.")
        case .snowAngel: return tr("Keep the arc wide, and your ribs down as your arms rise.")
        case .externalRotation: return tr("Keep your elbows against your sides, as if holding a towel under each arm.")
        case .overheadReach: return tr("Reach up, not back, and keep your ribs over your hips.")
        case .fullStretch: return tr("Grow tall as you reach, and keep your shoulders easy.")
        case .upperBackStretch: return tr("Push your hands away and tuck your chin a little.")
        case .chestStretch: return tr("Open from the chest, with your chin level and your lower back still.")
        case .catCow: return tr("Let the movement travel along your spine, slowly; small is fine.")
        case .hipHinge: return tr("Fold at the hips, not the waist, and keep your chest open.")
        case .backExtension: return tr("Lift the chest first; the lean is small.")
        case .torsoCircles: return tr("Keep your weight even on the chair, and the circles small.")
        case .sideBend: return tr("Bend straight to the side, as if between two panes of glass.")
        case .twist: return tr("Keep your hips facing forward: turn from the waist up, and let your head follow.")
        case .reachAcross: return tr("Keep your feet on the floor, and let the reach turn your shoulders a little.")
        }
    }
}
