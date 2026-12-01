// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// MoveWell's test catalogue: for each standard test, what it shows, what is needed, where the phone goes, what
// the helper does, what is said aloud and how it is timed — following the published protocols (CDC STEADI TUG,
// 30-Second Chair Stand and 4-Stage Balance; the SPPB; WS/T 887—2026 appendices C and D; the Senior Fitness Test,
// Rikli & Jones 2013, for the arm curl, 2-minute step, chair sit-and-reach and back scratch; the UDDGait dual-task
// TUG, Åhman 2020; TURN 180, Gamerman 2019). Words only: the numbers are in Assessment/Resources/standards.json.

import Foundation

enum Stance: String, CaseIterable, Identifiable, Sendable {
    case sideBySide = "side_by_side", semiTandem = "semi_tandem", tandem
    /// Named by the standing leg. Both feet get their turn, and only after the heel-to-toe position was held.
    case singleLegRight = "single_leg_right", singleLegLeft = "single_leg_left"
    /// Older records: one foot, either side.
    case singleLeg = "single_leg"
    var id: String { rawValue }

    /// The order of the test. On one's own it stops before standing on one foot, which needs someone standing by.
    static func sequence(alone: Bool) -> [Stance] {
        alone ? [.sideBySide, .semiTandem, .tandem] : [.sideBySide, .semiTandem, .tandem, .singleLegRight, .singleLegLeft]
    }

    var onOneFoot: Bool { [.singleLegRight, .singleLegLeft, .singleLeg].contains(self) }

    /// The positions a balance record offered (for "n of m held"): its own order, or the older four.
    static func offered(_ r: CheckRecord) -> [Stance] {
        if r.timed?.stances?.contains(where: { $0.stance == Stance.singleLeg.rawValue }) == true {
            return [.sideBySide, .semiTandem, .tandem, .singleLeg]
        }
        return sequence(alone: r.conditions?.tester == .selfAlone)
    }

    var title: String {
        switch self {
        case .sideBySide: return tr("Feet side by side")
        case .semiTandem: return tr("Half step: the instep touches the big toe")
        case .tandem: return tr("Heel to toe, one foot in front of the other")
        case .singleLegRight: return tr("Stand on the right foot")
        case .singleLegLeft: return tr("Stand on the left foot")
        case .singleLeg: return tr("Stand on one foot")
        }
    }

    var spoken: String {
        switch self {
        case .sideBySide: return tr("Stand with your feet side by side, touching. Keep your eyes open and do not move your feet.")
        case .semiTandem: return tr("Move one foot half a step forward, so the instep touches the big toe of the other foot.")
        case .tandem: return tr("Put one foot directly in front of the other, heel touching toe.")
        case .singleLegRight: return tr("Now lift your left foot off the floor and stand on your right foot.")
        case .singleLegLeft: return tr("Now lift your right foot off the floor and stand on your left foot.")
        case .singleLeg: return tr("Lift one foot off the floor and stand on the other.")
        }
    }
}

struct CheckInfo {
    let kind: CheckKind
    let title: String
    let short: String
    let shows: String
    let equipment: [String]
    let camera: String
    let helper: String
    let spoken: String
    let timing: String
    let source: String
    /// A helper must time or stand by (STEADI: stand next to the person). Alone, only the video estimate exists.
    let helperRecommended: Bool
    let minutes: Int
}

enum CheckCatalog {
    static func info(_ kind: CheckKind) -> CheckInfo {
        switch kind {
        case .tug:
            return CheckInfo(
                kind: kind, title: tr("Timed Up and Go"), short: tr("TUG"),
                shows: tr("Standing up, walking, turning and sitting down: everyday mobility and balance in one test."),
                equipment: [tr("A sturdy chair with armrests, seat about 46 cm high, against a wall"),
                            tr("A mark on the floor 3 metres in front of the chair"),
                            tr("Usual shoes, and the usual walking aid if one is used")],
                camera: tr("Phone on its side (landscape) on a shelf or stand at about waist height, 3 to 4 metres to the side of the walking line, so that the chair and the 3 m mark are both in view."),
                helper: tr("Stand beside the person on the side away from the phone, ready to help. Tap Stop when their back is against the chair again."),
                spoken: tr("Sit back in the chair with your arms on the armrests. When you hear Go, stand up, walk at your normal pace to the line on the floor, turn around, walk back and sit down again."),
                timing: tr("Timed from Go until the person sits back down."),
                source: "CDC STEADI · WS/T 887—2026", helperRecommended: true, minutes: 3)
        case .chair5:
            return CheckInfo(
                kind: kind, title: tr("Five chair stands"), short: tr("5× stand"),
                shows: tr("Leg strength and power: how quickly the legs lift the body five times."),
                equipment: [tr("A straight-backed chair without armrests, seat about 43 to 46 cm high, against a wall")],
                camera: tr("Phone at about knee to hip height, 2 to 3 metres away, at an angle of about 45° to the front of the chair."),
                helper: tr("Stand next to the person. Tap Stop the moment they stand up straight for the fifth time."),
                spoken: tr("Cross your arms over your chest. When you hear Go, stand up straight and sit down again five times, as quickly as you safely can, without stopping."),
                timing: tr("Timed from Go until standing up straight for the fifth time."),
                source: "SPPB · AWGS 2019 · EWGSOP2 · WHO ICOPE", helperRecommended: true, minutes: 2)
        case .chair30:
            return CheckInfo(
                kind: kind, title: tr("30-second chair stand"), short: tr("30 s stand"),
                shows: tr("Leg strength and endurance: how many full stands in 30 seconds."),
                equipment: [tr("A straight-backed chair without armrests, seat about 43 cm high, against a wall")],
                camera: tr("Phone at about knee to hip height, 2 to 3 metres away, at an angle of about 45° to the front of the chair."),
                helper: tr("Stand next to the person and count each full stand aloud."),
                spoken: tr("Sit in the middle of the chair with your arms crossed at the wrists against your chest and your feet flat on the floor. When you hear Go, stand up fully and sit down again, as many times as you can, until you hear Stop."),
                timing: tr("The app says Go and, 30 seconds later, Stop. A stand more than halfway up at Stop counts."),
                source: "CDC STEADI", helperRecommended: false, minutes: 2)
        case .balance:
            return CheckInfo(
                kind: kind, title: tr("Standing balance"), short: tr("Balance"),
                shows: tr("Balance as the base of support gets smaller: up to five positions, ten seconds each, ending with standing on each foot."),
                equipment: [tr("A clear floor next to a kitchen counter or a sturdy table to hold if needed"),
                            tr("No walking aid; eyes open")],
                camera: tr("Phone 2 to 3 metres in front, at about hip height, with the whole body and both feet in view."),
                helper: tr("Help the person into each position, then let go and tap Start. Tap Lost balance if they move their feet or hold on."),
                spoken: tr("I will show you some positions. Try to stand in each one for ten seconds. You can move your arms or body to keep your balance, but do not move your feet."),
                timing: tr("Ten seconds per position. A position not held ends the test, except that standing on one foot is tried on both feet. Standing on one foot comes only after the heel-to-toe position was held, and only with someone standing by."),
                source: "CDC STEADI · SPPB", helperRecommended: false, minutes: 3)
        case .walk4m:
            return CheckInfo(
                kind: kind, title: tr("4-metre walk"), short: tr("4 m walk"),
                shows: tr("Usual walking speed, one of the strongest single signs of how an older person is doing."),
                equipment: [tr("A clear, level path at least 6 metres long"),
                            tr("Tape on the floor at the start (0 m) and 4 metres further"),
                            tr("Usual shoes, and the usual walking aid if one is used")],
                camera: tr("Phone on its side (landscape) on a stand 3 to 4 metres to the side of the path, level with the middle of the 4 metres, so both lines are in view."),
                helper: tr("Walk a little behind the person. Tap Stop when the first foot passes the 4 m line."),
                spoken: tr("Stand with your toes touching the start line. When you hear Go, walk at your usual pace, as if walking down the street, and keep going past the second line."),
                timing: tr("Timed from Go until the front foot passes the 4 m line. Two walks; the faster one counts."),
                source: "WS/T 887—2026 · SPPB · WFG 2022", helperRecommended: true, minutes: 3)
        case .tremor:
            return CheckInfo(
                kind: kind, title: tr("Tremor recording"), short: tr("Tremor"),
                shows: tr("A short recording of the hands at rest and held out, for the doctor. The video estimates the rhythm's frequency; it does not say what causes it."),
                equipment: [tr("A chair facing the phone, 1.5 to 2 metres away, in good light")],
                camera: tr("Phone at chest height, with both hands, elbows and shoulders in view."),
                helper: tr("Help to start the recording; no timing is needed."),
                spoken: tr("Sit comfortably. First rest your hands on your thighs and let them relax."),
                timing: tr("20 seconds with the hands at rest, then 20 seconds with the arms held out in front."),
                source: "Williams 2021", helperRecommended: false, minutes: 2)
        case .armCurl:
            return CheckInfo(
                kind: kind, title: tr("30-second arm curl"), short: tr("Arm curl"),
                shows: tr("Upper-body strength: full curls of a hand weight in 30 seconds (Senior Fitness Test)."),
                equipment: [tr("A straight-backed chair without armrests, against a wall"),
                            tr("A hand weight: 2.3 kg (5 lb) for women, 3.6 kg (8 lb) for men")],
                camera: tr("Phone on a stand at chest height, about 2 metres away on the side of the arm with the weight, so the whole arm is seen from the side."),
                helper: tr("Kneel or sit beside the arm with the weight, with your fingers lightly on the upper arm, and count each full curl aloud."),
                spoken: tr("Sit up straight with your feet flat on the floor. Hold the weight with the arm hanging straight down beside the chair, palm facing in. When you hear Go, curl the weight all the way up, turning the palm up, then lower it until the arm is straight. Keep the upper arm still, and keep going until you hear Stop."),
                timing: tr("The app says Go and, 30 seconds later, Stop. A curl more than halfway up at Stop counts."),
                source: "Rikli & Jones, Senior Fitness Test", helperRecommended: false, minutes: 2)
        case .step2min:
            return CheckInfo(
                kind: kind, title: tr("2-minute step"), short: tr("2-min step"),
                shows: tr("Endurance: how many times the right knee reaches a set height in 2 minutes of stepping in place (Senior Fitness Test)."),
                equipment: [tr("A wall or counter to hold if needed"),
                            tr("Tape on the wall at the target height: halfway between the kneecap and the top of the hip bone"),
                            tr("A tape measure")],
                camera: tr("Phone on a stand at hip height, 2 to 3 metres to the side, with the whole body and the tape on the wall in view."),
                helper: tr("Stand to the side, ready to help. Watch the right knee and count each time it reaches the tape."),
                spoken: tr("Stand beside the wall. When you hear Go, step in place, lifting each knee up to the tape, right knee first, until you hear Stop. You may slow down or rest if you need to; the clock keeps going."),
                timing: tr("The app says Go and, 2 minutes later, Stop, and says when one minute has passed and when 30 seconds are left. Only the right knee reaching the tape counts."),
                source: "Rikli & Jones, Senior Fitness Test", helperRecommended: true, minutes: 4)
        case .sitReach:
            return CheckInfo(
                kind: kind, title: tr("Chair sit-and-reach"), short: tr("Sit-and-reach"),
                shows: tr("Flexibility of the back of the leg: how far the fingertips reach past (+) or short of (−) the toes (Senior Fitness Test)."),
                equipment: [tr("A chair about 43 cm high, steady against a wall"),
                            tr("A ruler of about 45 cm (18 inches)")],
                camera: tr("Phone on a stand at seat height, 2 to 2.5 metres away on the side of the straight leg, so the leg, both hands and the foot are seen from the side."),
                helper: tr("Kneel beside the straight leg with the ruler’s 0 at the tip of the shoe, and read the distance during the 2-second hold, to about 1 cm: past the toes is plus, short of them minus. If the straight knee bends, ask for a slow sit-back until it is straight before reading."),
                spoken: tr("Sit on the front edge of the chair. Stretch one leg out straight, heel on the floor and toes pointing up, and keep the other foot flat. Put one hand on top of the other with the middle fingers even. Breathe out and bend forward slowly, reaching along the leg towards the toes, and hold for two seconds. Do not bounce, and keep the knee straight. Practise twice, then do two trials."),
                timing: tr("No timing: two trials are measured with the ruler, and the better one counts."),
                source: "Rikli & Jones, Senior Fitness Test", helperRecommended: true, minutes: 3)
        case .backScratch:
            return CheckInfo(
                kind: kind, title: tr("Back scratch"), short: tr("Back scratch"),
                shows: tr("Shoulder flexibility: how close the middle fingers come behind the back, overlapping (+) or apart (−) (Senior Fitness Test)."),
                equipment: [tr("A ruler of about 45 cm (18 inches)")],
                camera: tr("Phone on a stand at shoulder height, 2 to 3 metres behind the person and a little to one side, so both hands behind the back are in view."),
                helper: tr("Stand behind the person, a little to the side away from the phone. Without moving the hands, guide the middle fingers towards each other if needed, then measure the overlap (+) or the gap (−) between their tips to about 1 cm. Do not pull the hands together."),
                spoken: tr("Stand up straight. Put one hand over the same shoulder, palm towards your back, and reach down the middle of your back as far as you can. Put the other hand behind your back, palm facing out, and reach up the middle of your back as far as you can, trying to touch or overlap the middle fingers. Do not grab your fingers or pull. Practise twice, then do two trials."),
                timing: tr("No timing: two trials are measured with the ruler, and the better one counts."),
                source: "Rikli & Jones, Senior Fitness Test", helperRecommended: true, minutes: 3)
        case .tugDual:
            return CheckInfo(
                kind: kind, title: tr("TUG while naming animals"), short: tr("TUG + animals"),
                shows: tr("The Timed Up and Go again, while naming as many different animals as possible. How much slower it is than the ordinary TUG is recorded for the doctor; it is not scored."),
                equipment: [tr("A sturdy chair with armrests, seat about 46 cm high, against a wall"),
                            tr("A mark on the floor 3 metres in front of the chair"),
                            tr("Usual shoes")],
                camera: tr("Phone on its side (landscape) on a shelf or stand at about waist height, 3 to 4 metres to the side of the walking line, so that the chair and the 3 m mark are both in view."),
                helper: tr("Stand beside the person on the side away from the phone, ready to help. Tap Stop when their back is against the chair again. If you can, also count the different animals named; the video has no sound, so they cannot be counted later."),
                spoken: tr("Sit back in the chair with your arms on the armrests. When you hear Go, stand up, walk at your normal pace to the line on the floor, turn around, walk back and sit down again. While you do this, name out loud as many different animals as you can."),
                timing: tr("Timed from Go until the person sits back down. It follows an ordinary TUG done today, timed by the helper, which took 15 seconds or less without a walking aid."),
                source: "Åhman 2020 (UDDGait)", helperRecommended: true, minutes: 3)
        case .turn180:
            return CheckInfo(
                kind: kind, title: tr("Turn on the spot"), short: tr("Turn"),
                shows: tr("Turning round on the spot, once each way: how many steps and seconds a half turn takes. Recorded for the doctor; it is not scored."),
                equipment: [tr("A clear floor with nothing to trip over"),
                            tr("A wall or counter to hold if needed")],
                camera: tr("Phone 2 to 3 metres in front, at about hip height, with the whole body and both feet in view."),
                helper: tr("Stand close by, ready to help. Count every step of each turn, the last one bringing the feet together included, and tap Turned when the person stands still facing the other way."),
                spoken: tr("Stand with your feet a little apart. When you hear Go, turn around to your right at your usual pace until you face the other way, and stand still."),
                timing: tr("Timed from each Go until the person stands still facing the other way. First to the right, then back to the left."),
                source: "TURN 180 (Gamerman 2019)", helperRecommended: true, minutes: 2)
        case .armDrift:
            return CheckInfo(
                kind: kind, title: tr("Arm drift and finger-to-nose"), short: tr("Arms"),
                shows: tr("Two classic checks of the arms, recorded for the doctor: holding both arms out with the eyes closed, then touching the nose with each index finger. The video measures how far each arm sinks or turns and how the finger reaches the nose; it does not say what causes a difference."),
                equipment: [tr("A sturdy chair without armrests facing the phone, 2 metres away, in good light"),
                            tr("Room to stretch the arms out to the sides")],
                camera: tr("Phone on a stand at chest height, 2 metres in front, with the head, both shoulders and both arms stretched out to the sides in view."),
                helper: tr("Help to start the recording and stay close by. Do not touch the arms during the test."),
                spoken: tr("Sit up straight with your back against the chair and your feet flat on the floor."),
                timing: tr("The app times each part: 20 seconds holding the arms out with the eyes closed, then 10 seconds of finger-to-nose with each arm."),
                source: "Pronator drift · BARS, SARA", helperRecommended: false, minutes: 3)
        case .handMoves:
            return CheckInfo(
                kind: kind, title: tr("Hand movements"), short: tr("Hands"),
                shows: tr("Three quick hand movements, each hand for 10 seconds: tapping the index finger on the thumb, opening and closing the hand, and turning the hand palm up and palm down. Recorded for the doctor: the video counts the movements and measures how big, fast and even they are."),
                equipment: [tr("A chair facing the phone, about 1 metre away, in good light")],
                camera: tr("Phone on a stand at shoulder height, about 1 metre in front, so both hands held up in front of the shoulders are in view. The video is recorded at 60 frames a second."),
                helper: tr("Help to start the recording; no timing is needed."),
                spoken: tr("Sit comfortably facing the phone, with both hands resting on your thighs."),
                timing: tr("The app says Go and, 10 seconds later, Stop, for each hand and each movement."),
                source: "Islam 2023 · Li 2018", helperRecommended: false, minutes: 3)
        case .footMoves:
            return CheckInfo(
                kind: kind, title: tr("Foot movements"), short: tr("Feet"),
                shows: tr("Two quick foot movements while sitting, each side for 10 seconds: tapping the front of the foot with the heel on the floor, and lifting the foot and putting it down. Recorded for the doctor: the video counts the movements and measures how big, fast and even they are."),
                equipment: [tr("A straight-backed chair facing the phone, 2 metres away"),
                            tr("Flat shoes or socks, on a clear floor")],
                camera: tr("Phone on a stand at knee to hip height, 2 metres in front, with the whole person and both feet in view."),
                helper: tr("Help to start the recording; no timing is needed."),
                spoken: tr("Sit with your back against the chair and both feet flat on the floor."),
                timing: tr("The app says Go and, 10 seconds later, Stop, for each foot and each movement."),
                source: "Li 2018", helperRecommended: false, minutes: 3)
        case .tandemWalk:
            return CheckInfo(
                kind: kind, title: tr("Heel-to-toe walk"), short: tr("Heel-to-toe"),
                shows: tr("Ten steps along a line, putting the heel of one foot right against the toes of the other. The helper counts the correct heel-to-toe steps out of 10, as the standard tandem-walking tests do. Recorded for the doctor; it is not scored."),
                equipment: [tr("A strip of tape 3 metres long on a clear, level floor, beside a wall or counter"),
                            tr("Socks or flat shoes")],
                camera: tr("Phone on a stand at hip height at the end of the line, 2 metres past it, facing the person, so the whole body and both feet are in view as they walk towards it."),
                helper: tr("Walk beside the person, close enough to steady them. Count the correct steps: a step is not correct with a gap of more than about 2 cm (a finger’s width) between heel and toe, a foot landing beside the line, holding on, or, with the arms crossed, letting go of them. Tap Finished after the tenth step, or when the person stops."),
                spoken: tr("Stand at the start of the line with your feet together. Cross your arms over your chest if you feel safe; otherwise keep them by your sides. When you hear Go, walk along the line, putting the heel of one foot right against the toes of the other, for ten steps. Look ahead and take your time."),
                timing: tr("First try three to five steps to get the idea. Then the ten counted steps, eyes open, timed from Go until the helper taps Finished."),
                source: "Cohen 2018 · FGA (Wrisley 2004)", helperRecommended: true, minutes: 3)
        case .heelToeWalk:
            return CheckInfo(
                kind: kind, title: tr("Walking on toes and heels"), short: tr("Toes, heels"),
                shows: tr("Up to ten steps on the toes, walking away from the phone, then up to ten steps on the heels, walking back towards it. The helper counts the steps before a heel, or the front of a foot, comes down. Recorded for the doctor; it is not scored."),
                equipment: [tr("A clear, level path of about 4 metres beside a kitchen counter or a wall to hold"),
                            tr("Socks or flat shoes")],
                camera: tr("Phone on a stand at hip height at one end of the path, so the whole body and both feet are in view: from behind on the way out, from the front on the way back."),
                helper: tr("Walk beside the person, ready to steady them. Count the steps on the toes before a heel touches the floor, and the steps on the heels before the front of a foot touches down, and note which foot. Tap Done at the end of each walk."),
                spoken: tr("Stand near the phone with your back to it, beside the counter. You may slide one hand along it."),
                timing: tr("Each walk is timed from Go until the helper taps Done: on the toes away from the phone, then on the heels back towards it. Stand on the toes, or on the heels, for a moment first, and walk only if it feels safe."),
                source: "Metro North telehealth neurological examination", helperRecommended: true, minutes: 3)
        case .screenTap:
            return CheckInfo(
                kind: kind, title: tr("Two-target tapping"), short: tr("Tapping"),
                shows: tr("With the phone flat on a table, tap two circles in turn with the index finger, as fast and as accurately as you can, for 30 seconds with each hand. The phone counts the taps and measures their speed, rhythm and accuracy. Recorded for the doctor; it is not scored."),
                equipment: [tr("A table to sit at, with the phone lying flat on it")],
                camera: tr("No camera: the phone lies flat on the table in front of you."),
                helper: tr("No helper is needed."),
                spoken: tr("Use one index finger and rest the other hand on the table."),
                timing: tr("30 seconds for each hand, the right hand first."),
                source: "iMotor two-target test · BRAIN test", helperRecommended: false, minutes: 2)
        case .spiral:
            return CheckInfo(
                kind: kind, title: tr("Spiral drawing"), short: tr("Spiral"),
                shows: tr("With the phone flat on a table, trace a spiral with the index finger, from the middle outwards, once with each hand. The phone keeps the line drawn and measures its speed, how far it strays from the spiral and any regular shake. Recorded for the doctor; it is not scored."),
                equipment: [tr("A table to sit at, with the phone lying flat on it")],
                camera: tr("No camera: the phone lies flat on the table in front of you."),
                helper: tr("No helper is needed."),
                spoken: tr("Trace the line with one index finger, keeping the rest of the hand off the screen."),
                timing: tr("No time limit: trace at your usual speed, the right hand first."),
                source: "Archimedean spiral · Sisti 2017", helperRecommended: false, minutes: 2)
        case .falls:
            return CheckInfo(kind: kind, title: tr("Falls questions"), short: tr("Falls"),
                             shows: tr("The three questions of the World Falls Guidelines and WS/T 887, and, if needed, how serious past falls were."),
                             equipment: [], camera: "", helper: "", spoken: "", timing: "", source: "WFG 2022 · WS/T 887—2026",
                             helperRecommended: false, minutes: 2)
        case .frail:
            return CheckInfo(kind: kind, title: tr("FRAIL scale"), short: tr("FRAIL"),
                             shows: tr("Five questions about tiredness, stairs, walking, illnesses and weight: a screen for frailty."),
                             equipment: [], camera: "", helper: "", spoken: "", timing: "", source: "Morley 2012 · WS/T 888—2026",
                             helperRecommended: false, minutes: 2)
        case .sarcF:
            return CheckInfo(kind: kind, title: tr("SARC-F"), short: tr("SARC-F"),
                             shows: tr("Five questions about strength, walking, rising, stairs and falls: a screen for muscle loss (sarcopenia)."),
                             equipment: [], camera: "", helper: "", spoken: "", timing: "", source: "Malmstrom 2013 · AWGS 2019 · EWGSOP2",
                             helperRecommended: false, minutes: 2)
        case .grip:
            return CheckInfo(kind: kind, title: tr("Grip strength"), short: tr("Grip"),
                             shows: tr("Measured with a hand dynamometer (at a clinic or with your own). Enter the best result in kilograms."),
                             equipment: [tr("A hand dynamometer")], camera: "", helper: "", spoken: "", timing: "",
                             source: "AWGS 2019 · EWGSOP2", helperRecommended: false, minutes: 1)
        case .calf:
            return CheckInfo(kind: kind, title: tr("Calf circumference"), short: tr("Calf"),
                             shows: tr("Measured with a soft tape around the widest part of the calf, sitting with the knee bent at a right angle. Use the thinner side."),
                             equipment: [tr("A soft measuring tape")], camera: "", helper: "", spoken: "", timing: "",
                             source: "AWGS 2019 · WS/T 888—2026", helperRecommended: false, minutes: 1)
        }
    }

    // MARK: formatting

    static func seconds(_ s: Double) -> String { tr("%@ s", L10n.number(s, digits: 1)) }
    static func speed(_ v: Double) -> String { tr("%@ m/s", L10n.number(v, digits: 2)) }
    /// A reach in cm with its sign: + past the toes, − short of them.
    static func signedCm(_ v: Double) -> String {
        let rounded = (v * 10).rounded() / 10
        let sign = rounded > 0 ? "+" : (rounded < 0 ? "−" : "")
        return tr("%@ cm", sign + L10n.number(abs(rounded), digits: 1))
    }

    /// The headline value of a record as text (the standard value; the video estimate is shown separately).
    static func value(_ r: CheckRecord) -> String? {
        if r.timed?.unable == true { return tr("Could not do it") }
        switch r.kind {
        case .tug, .chair5: return r.timed?.seconds.map(seconds)
        case .walk4m:
            guard let s = r.timed?.seconds else { return nil }
            return tr("%1$@ (%2$@)", speed(4 / s), seconds(s))
        case .chair30: return r.timed?.count.map { tr("%lld stands", $0) }
        case .balance:
            guard let st = r.timed?.stances, !st.isEmpty else { return nil }
            let held = st.filter(\.completed).count
            return tr("%1$lld of %2$lld positions held", held, Stance.offered(r).count)
        case .grip: return r.timed?.value.map { tr("%@ kg", L10n.number($0, digits: 1)) }
        case .calf:
            if let v = r.timed?.value { return tr("%@ cm", L10n.number(v, digits: 1)) }
            return r.timed?.fingerRing.map(ringText)
        case .armCurl: return r.timed?.count.map { tr("%lld curls", $0) }
        case .step2min: return r.timed?.count.map { tr("%lld steps", $0) }
        case .sitReach, .backScratch: return r.timed?.value.map(signedCm)
        case .tugDual:
            guard let s = r.timed?.seconds else { return nil }
            guard let cost = r.dualTaskCostPercent else { return seconds(s) }
            return tr("%1$@ (%2$@)", seconds(s), dualTaskCost(cost))
        case .turn180:
            guard let turns = r.timed?.turns, !turns.isEmpty else { return nil }
            return turns.map(turnText).joined(separator: " · ")
        case .tandemWalk:
            return r.timed?.tandemSteps.map { tr("%lld of 10 heel-to-toe steps", $0) }
        case .heelToeWalk:
            guard let t = r.timed, t.toeSteps != nil || t.heelSteps != nil else { return nil }
            return tr("Toes %1$@ · heels %2$@", t.toeSteps.map { tr("%lld of 10", $0) } ?? "—", t.heelSteps.map { tr("%lld of 10", $0) } ?? "—")
        case .screenTap:
            guard let taps = r.touch?.taps, !taps.isEmpty else { return nil }
            return handPair(taps["right"]?.taps.map { tr("%lld taps", $0) }, taps["left"]?.taps.map { tr("%lld taps", $0) })
        case .spiral:
            guard let sp = r.touch?.spirals, !sp.isEmpty else { return nil }
            return handPair(sp["right"]?.duration_s.map(seconds), sp["left"]?.duration_s.map(seconds))
        case .frail, .sarcF, .falls, .tremor, .armDrift, .handMoves, .footMoves: return nil
        }
    }

    /// "Right 92 taps · left 81 taps": a value for each hand (a dash for a hand not done).
    static func handPair(_ right: String?, _ left: String?) -> String {
        tr("Right %1$@ · left %2$@", right ?? "—", left ?? "—")
    }

    /// A foot that came down first ("left" / "right" / "both") in words.
    static func droppedText(_ side: String?) -> String {
        switch side ?? "" {
        case "left": return tr("left foot")
        case "right": return tr("right foot")
        case "both": return tr("both feet")
        default: return tr("neither foot")
        }
    }

    /// The side a test was done on, as the record says it (nil for tests without one).
    static func sideText(_ kind: CheckKind, _ side: String) -> String? {
        let left = side == "left"
        switch kind {
        case .armCurl: return left ? tr("left arm") : tr("right arm")
        case .sitReach: return left ? tr("left leg") : tr("right leg")
        case .backScratch: return left ? tr("left hand over the shoulder") : tr("right hand over the shoulder")
        default: return nil
        }
    }

    /// The dual-task cost in words: "12 % slower than the ordinary TUG" (or faster).
    static func dualTaskCost(_ percent: Double) -> String {
        let p = L10n.percent(abs(percent) / 100)
        return percent >= 0 ? tr("%@ slower than the ordinary TUG", p) : tr("%@ faster than the ordinary TUG", p)
    }

    /// The finger-ring test's answer in words.
    static func ringText(_ answer: String) -> String {
        switch answer {
        case "smaller": return tr("Finger ring: calf smaller (gap)")
        case "fits": return tr("Finger ring: calf just fits")
        default: return tr("Finger ring: calf bigger")
        }
    }

    /// "Right: 4 steps, 2.1 s".
    static func turnText(_ t: TurnTrial) -> String {
        let way = t.direction == "left" ? tr("Left") : tr("Right")
        var parts: [String] = []
        if let n = t.steps { parts.append(tr("%lld steps", n)) }
        if let s = t.seconds { parts.append(seconds(s)) }
        return tr("%1$@: %2$@", way, parts.isEmpty ? "—" : parts.joined(separator: ", "))
    }

    static func observationTitle(_ o: GaitObservation) -> String {
        switch o {
        case .slowTentative: return tr("Slow, tentative pace")
        case .lossOfBalance: return tr("Loss of balance")
        case .shortStrides: return tr("Short strides")
        case .littleArmSwing: return tr("Little or no arm swing")
        case .steadyingOnWalls: return tr("Steadying on walls or furniture")
        case .shuffling: return tr("Shuffling")
        case .enBlocTurning: return tr("Turning the whole body at once")
        case .aidMisuse: return tr("Walking aid not used properly")
        }
    }

    // MARK: home screen

    /// The tests done on video, in the order the home screen shows them.
    static let videoTests: [CheckKind] = [.tug, .tugDual, .chair5, .chair30, .walk4m, .balance, .turn180, .armCurl, .step2min,
                                          .sitReach, .backScratch, .tremor]

    /// The neurological movement tests (shown when the module is on in the profile): seated, then walking, then on
    /// the touchscreen.
    static let neuroTests: [CheckKind] = [.armDrift, .handMoves, .footMoves, .tandemWalk, .heelToeWalk, .screenTap, .spiral]

    /// The tests the home screen offers: the video tests, and the neurological ones when the module is on.
    static func offered(_ person: Person?) -> [CheckKind] {
        person?.neuroTests == true ? videoTests + neuroTests : videoTests
    }

    /// A small picture for each test and questionnaire (SF Symbols).
    static func symbol(_ kind: CheckKind) -> String {
        switch kind {
        case .tug: return "figure.walk.motion"
        case .chair5: return "chair"
        case .chair30: return "timer"
        case .walk4m: return "figure.walk"
        case .balance: return "figure.stand"
        case .tremor: return "hand.raised"
        case .armCurl: return "dumbbell"
        case .step2min: return "figure.step.training"
        case .sitReach: return "figure.flexibility"
        case .backScratch: return "figure.arms.open"
        case .tugDual: return "bubble.left.and.text.bubble.right"
        case .turn180: return "arrow.triangle.2.circlepath"
        case .armDrift: return "hand.point.up.left"
        case .handMoves: return "hand.tap"
        case .footMoves: return "shoeprints.fill"
        case .tandemWalk: return "point.topleft.down.to.point.bottomright.curvepath"
        case .heelToeWalk: return "figure.walk.departure"
        case .screenTap: return "hand.tap.fill"
        case .spiral: return "scribble.variable"
        case .falls: return "figure.fall"
        case .frail: return "battery.25"
        case .sarcF: return "figure.strengthtraining.traditional"
        case .grip: return "hand.raised.fingers.spread"
        case .calf: return "ruler"
        }
    }

    /// The video's estimate of a test's headline value ("≈ 11.8 s"): experimental, shown but never scored.
    static func videoValue(_ r: CheckRecord) -> String? {
        guard let v = r.video else { return nil }
        switch r.kind {
        case .tug: return v.tug?.time_s.map { tr("≈ %@", seconds($0)) }
        case .chair5: return v.chair?.time_s.map { tr("≈ %@", seconds($0)) }
        case .chair30: return v.chair?.count.map { tr("≈ %@", tr("%lld stands", $0)) }
        case .walk4m:
            guard let t = v.walk?.time_s, t > 0 else { return nil }
            return tr("≈ %@", tr("%1$@ (%2$@)", speed(4 / t), seconds(t)))
        case .balance:
            guard let b = v.balance, !b.isEmpty else { return nil }
            return tr("≈ %@", tr("%1$lld of %2$lld positions held", b.filter { $0.held_full == true }.count, Stance.offered(r).count))
        case .tremor:
            let hz = v.tremor?.sides.values.filter { $0.rhythmic == true }.compactMap(\.frequency_hz).max()
            return hz.map { tr("≈ %@", tr("%@ Hz", L10n.number($0, digits: 1))) } ?? (v.tremor != nil ? tr("No clear rhythm") : nil)
        case .armCurl: return v.armCurl?.count.map { tr("≈ %@", tr("%lld curls", $0)) }
        case .step2min: return v.step?.count.map { tr("≈ %@", tr("%lld steps", $0)) }
        case .sitReach: return v.sitReach?.reach_cm.map { tr("≈ %@", signedCm($0)) }
        case .backScratch: return v.backScratch?.score_cm.map { tr("≈ %@", signedCm($0)) }
        case .tugDual: return v.tug?.time_s.map { tr("≈ %@", seconds($0)) }
        case .turn180:
            guard let turns = v.turn?.turns.filter({ $0.steps != nil }), !turns.isEmpty else { return nil }
            return tr("≈ %@", turns.map { t in turnText(TurnTrial(direction: t.direction ?? "right", steps: t.steps, seconds: t.from_cue_s)) }
                .joined(separator: " · "))
        case .armDrift:
            // The touches of each arm's finger-to-nose; without them, that the arms held out were measured.
            guard let a = v.armExam else { return nil }
            let touches = { (side: String) in a.finger_nose[side]?.touches.map { tr("%lld touches", $0) } }
            if touches("right") != nil || touches("left") != nil { return tr("≈ %@", handPair(touches("right"), touches("left"))) }
            return a.drift.values.contains { $0.drop_pct != nil } ? tr("Arms held out: measured") : nil
        case .handMoves, .footMoves:
            // The first movement counted on either side, by name.
            guard let e = r.kind == .handMoves ? v.hands : v.feet else { return nil }
            for task in ["finger_tap", "open_close", "pron_sup", "toe_tap", "leg_agility"] {
                let count = { (side: String) in e.tasks.first { $0.task == task && $0.side == side }?.count.map { tr("%lld movements", $0) } }
                if count("right") != nil || count("left") != nil {
                    return tr("≈ %@", tr("%1$@: %2$@", taskShort(task), handPair(count("right"), count("left"))))
                }
            }
            return nil
        default: return nil
        }
    }

    /// A timed part of a neurological test in two or three words (the result lines and the labels of its video).
    static func taskShort(_ task: String) -> String {
        switch task {
        case "drift": return tr("Arms held out")
        case "finger_nose": return tr("Finger to nose")
        case "finger_tap": return tr("Finger tapping")
        case "open_close": return tr("Opening and closing")
        case "pron_sup": return tr("Turning the palm")
        case "toe_tap": return tr("Toe tapping")
        case "leg_agility": return tr("Lifting the foot")
        case "tandem": return tr("Heel-to-toe steps")
        case "toe_walk": return tr("On the toes")
        case "heel_walk": return tr("On the heels")
        default: return task
        }
    }

    static func testerTitle(_ t: Tester) -> String {
        switch t {
        case .selfAlone: return tr("On my own")
        case .family: return tr("With family or a friend")
        case .professional: return tr("With a health professional")
        }
    }
}
