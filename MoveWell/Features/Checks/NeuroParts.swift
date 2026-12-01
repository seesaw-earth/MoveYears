// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The neurological tests' scripts: the parts the app says and times while recording, in order, and their safety
// questions and the earlier test each one follows.
//
// Protocols (record-only; the wording is MoveWell's own, not a rating scale's):
//   arm drift: both arms straight out in front at shoulder height, palms up, eyes closed, 20 s (pronator drift:
//     20–30 s); finger-to-nose with each arm from the arm stretched out to the side, 10 s each (BARS, SARA);
//   hand movements, each hand 10 s: tapping the index finger on the thumb, opening and closing the hand, turning the
//     palm up and down with the arm stretched towards the phone (video analysis as in Islam 2023);
//   foot movements, each foot 10 s, seated: tapping the forefoot with the heel down, lifting the foot (Li 2018);
//   heel-to-toe walk: ten steps, eyes open, correct steps out of 10 counted by the helper (Cohen 2018; FGA item 7);
//   walking on the toes away from the phone and on the heels towards it, up to ten steps each, after standing on the
//     toes or heels for a moment, only if it feels safe (Metro North telehealth neurological examination).

import Foundation

struct NeuroPart {
    /// TaskWindow.task ("turn": the turn between the two walks, not a part of the test).
    let task: String
    let side: String
    /// Said before the part (empty: the test's own instruction already said it).
    let say: String
    /// Fixed length (s); nil: until the helper taps.
    let seconds: Double?
    /// "Ready… Go!" before it starts.
    let go: Bool
    /// Said when it ends (nil: nothing).
    let after: String?
    /// Shown on the screen while it runs.
    let title: String

    static func script(_ kind: CheckKind) -> [NeuroPart] {
        switch kind {
        case .armDrift:
            return [
                NeuroPart(task: "drift", side: "both",
                          say: tr("Hold both arms straight out in front of you at shoulder height, palms up, as if carrying a tray. Now close your eyes and keep your arms still until I say open."),
                          seconds: 20, go: false, after: tr("Open your eyes, and lower your arms."), title: tr("Arms out, eyes closed")),
                NeuroPart(task: "finger_nose", side: "right",
                          say: tr("Next, the right arm. Stretch it out to the side at shoulder height, index finger pointing. When you hear Go, touch the tip of your nose with your index finger, then stretch the arm out again, and keep going at an even pace until you hear Stop."),
                          seconds: 10, go: true, after: tr("Stop. Lower your arm."), title: tr("Right arm: finger to nose")),
                NeuroPart(task: "finger_nose", side: "left",
                          say: tr("Now the left arm. Stretch it out to the side at shoulder height, index finger pointing. When you hear Go, touch the tip of your nose with your index finger, then stretch the arm out again, and keep going at an even pace until you hear Stop."),
                          seconds: 10, go: true, after: tr("Stop. Lower your arm."), title: tr("Left arm: finger to nose")),
            ]
        case .handMoves:
            return [
                NeuroPart(task: "finger_tap", side: "right",
                          say: tr("Hold your right hand up in front of your right shoulder, palm towards the phone. When you hear Go, tap your index finger on your thumb, opening them wide each time, as fast and as wide as you can, until you hear Stop."),
                          seconds: 10, go: true, after: tr("Stop. Rest your hand."), title: tr("Right hand: finger tapping")),
                NeuroPart(task: "finger_tap", side: "left",
                          say: tr("Now the left hand, in front of your left shoulder, palm towards the phone. When you hear Go, tap your index finger on your thumb, opening them wide each time, as fast and as wide as you can."),
                          seconds: 10, go: true, after: tr("Stop. Rest your hand."), title: tr("Left hand: finger tapping")),
                NeuroPart(task: "open_close", side: "right",
                          say: tr("Hold your right hand up again, palm towards the phone. When you hear Go, make a tight fist and open the hand fully, again and again, as fast and as fully as you can."),
                          seconds: 10, go: true, after: tr("Stop. Rest your hand."), title: tr("Right hand: opening and closing")),
                NeuroPart(task: "open_close", side: "left",
                          say: tr("Now the left hand, palm towards the phone. When you hear Go, make a tight fist and open the hand fully, again and again, as fast and as fully as you can."),
                          seconds: 10, go: true, after: tr("Stop. Rest your hand."), title: tr("Left hand: opening and closing")),
                NeuroPart(task: "pron_sup", side: "right",
                          say: tr("Stretch your right arm out towards the phone, palm down. When you hear Go, turn the palm up and down, again and again, as fast and as fully as you can."),
                          seconds: 10, go: true, after: tr("Stop. Rest your arm."), title: tr("Right hand: turning")),
                NeuroPart(task: "pron_sup", side: "left",
                          say: tr("Now stretch your left arm out towards the phone, palm down. When you hear Go, turn the palm up and down, again and again, as fast and as fully as you can."),
                          seconds: 10, go: true, after: tr("Stop. Rest your arm."), title: tr("Left hand: turning")),
            ]
        case .footMoves:
            return [
                NeuroPart(task: "toe_tap", side: "right",
                          say: tr("Keep your right heel on the floor. When you hear Go, tap the front of your right foot up and down, as fast and as high as you can, until you hear Stop."),
                          seconds: 10, go: true, after: tr("Stop."), title: tr("Right foot: toe tapping")),
                NeuroPart(task: "toe_tap", side: "left",
                          say: tr("Now keep your left heel on the floor. When you hear Go, tap the front of your left foot up and down, as fast and as high as you can."),
                          seconds: 10, go: true, after: tr("Stop."), title: tr("Left foot: toe tapping")),
                NeuroPart(task: "leg_agility", side: "right",
                          say: tr("Next, lift your whole right foot off the floor and put it down again. When you hear Go, do it again and again, as fast and as high as you comfortably can."),
                          seconds: 10, go: true, after: tr("Stop."), title: tr("Right foot: lifting")),
                NeuroPart(task: "leg_agility", side: "left",
                          say: tr("Now the left foot. When you hear Go, lift it off the floor and put it down again and again, as fast and as high as you comfortably can."),
                          seconds: 10, go: true, after: tr("Stop."), title: tr("Left foot: lifting")),
            ]
        case .tandemWalk:
            return [NeuroPart(task: "tandem", side: "both", say: "", seconds: nil, go: true, after: tr("Stop."), title: tr("Ten heel-to-toe steps"))]
        case .heelToeWalk:
            return [
                NeuroPart(task: "toe_walk", side: "both",
                          say: tr("Rise up on your toes and hold for a moment. If you feel safe, when you hear Go, walk away from the phone on your toes, as high as you can, for ten steps."),
                          seconds: nil, go: true, after: nil, title: tr("On the toes, away from the phone")),
                NeuroPart(task: "turn", side: "both",
                          say: tr("Stop, and come down. Turn round slowly and stand facing the phone."),
                          seconds: nil, go: false, after: nil, title: tr("Turn round")),
                NeuroPart(task: "heel_walk", side: "both",
                          say: tr("Lift the front of your feet and stand on your heels for a moment. If you feel safe, when you hear Go, walk towards the phone on your heels, toes as high as you can, for ten steps."),
                          seconds: nil, go: true, after: tr("Stop, and come down."), title: tr("On the heels, towards the phone")),
            ]
        default:
            return []
        }
    }
}

extension CheckCatalog {
    /// Asked before every neurological test: a new one-sided problem is a reason to get help, not to test.
    static var strokeQuestion: String {
        tr("In the past few days, has anything come on suddenly: weakness or numbness on one side, a drooping face, trouble speaking or understanding, or a change in vision?")
    }

    /// The questions before a test (any yes: not today). The test's own conditions follow the general ones.
    static func safetyQuestions(_ kind: CheckKind) -> [String] {
        let chest = tr("Do you have chest pain, dizziness or shortness of breath today?")
        let general = [chest,
                       tr("Have you fallen or been injured in the past two weeks?"),
                       tr("Do you need someone’s help to stand up from a chair?"),
                       tr("Do you have pain that stops you from walking or standing today?"),
                       tr("Have you had surgery on your legs, hips or back in the past three months?")]
        let dizzy = tr("Have you had dizziness or a spinning feeling in the past month?")
        let holdOn = tr("Do you need to hold on to something to stand steadily?")
        let arms = tr("Do you have pain in your shoulders, arms or hands today that stops you moving them?")
        switch kind {
        case .turn180:
            return general + [dizzy, holdOn]
        case .backScratch:
            return general + [tr("Do you have shoulder pain today?"), tr("Have you had shoulder surgery in the past six months?"), holdOn]
        case .armDrift:
            return [chest, strokeQuestion, arms, tr("Have you had shoulder surgery in the past six months?")]
        case .handMoves, .screenTap, .spiral:
            return [chest, strokeQuestion, arms]
        case .footMoves:
            return [chest, strokeQuestion, tr("Do you have pain in your hips, knees or feet today that stops you moving them?"),
                    tr("Have you had surgery on your legs, hips or back in the past three months?")]
        case .tandemWalk:
            return general + [strokeQuestion, dizzy, tr("Do you need a walking aid or someone’s arm to walk around indoors?")]
        case .heelToeWalk:
            return general + [strokeQuestion, dizzy, tr("Do you need a walking aid or someone’s arm to walk around indoors?"),
                              tr("Do you have pain in your feet or ankles today?")]
        default:
            return general
        }
    }

    /// The earlier, easier test a neurological walking test follows (nil: none).
    static func gate(_ kind: CheckKind) -> (title: String, body: String)? {
        switch kind {
        case .tandemWalk:
            return (tr("First, the standing balance"),
                    tr("The heel-to-toe walk is harder than standing heel to toe. It comes only after the standing balance test, with the heel-to-toe position held for the full 10 seconds. If that position could not be held, leave this walk out."))
        case .heelToeWalk:
            return (tr("First, the standing balance"),
                    tr("Walking on the toes and on the heels asks a lot of balance. It comes only after the standing balance test, with the half-step position held for the full 10 seconds."))
        default:
            return nil
        }
    }

    /// The latest standing balance test held the position the walking test follows.
    static func gateOpen(_ kind: CheckKind, _ balance: [CheckRecord]) -> Bool {
        guard let latest = balance.first(where: { $0.timed?.stances?.isEmpty == false }) else { return false }
        let need: Stance = kind == .tandemWalk ? .tandem : .semiTandem
        return latest.timed?.stances?.contains { $0.stance == need.rawValue && $0.completed } == true
    }
}
