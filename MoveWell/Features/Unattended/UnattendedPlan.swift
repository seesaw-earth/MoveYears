// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// What the unattended mode offers, and in what order. One iPhone on a stand is the camera, a TV is the screen, and
// nobody stands beside the person, so:
//
// - Never alone: the dual-task TUG (needs a helper-timed TUG and someone counting the animals), the turn on the spot
//   (dizziness; MoveWell's rule is someone standing by), the heel-to-toe walk (the helper walks alongside and counts
//   the correct steps), walking on the toes and heels (only the standing version, holding the counter: Metro North's
//   alternative when walking is not safe), and standing on one foot (the balance test stops after heel to toe, as
//   it already does alone).
// - Green (no falls in the past year, not unsteady, not worried about falling, no walking aid, FRAIL below 3 — each
//   known: an unanswered question, or no FRAIL result from the past 90 days, keeps it yellow; UnattendedEligibility):
//   also the 4 m walk and the TUG, the 2-minute step and the back scratch.
// - Yellow (anything else): only the tests done seated or beside the chair and the counter.
//
// Stations, so the phone moves as little as possible: the table (the touchscreen tests, phone in hand), the phone
// upright on its stand in front of the chair (seated, then standing beside the counter, then the hand movements
// with the chair moved to about a metre), and the phone on its side to the side of the walking path (green only).

import Foundation

enum UnattendedStation: String, Sendable {
    /// The phone flat on the table: the touchscreen tests.
    case table
    /// The phone upright, the person seated in front of it.
    case seated
    /// The hand movements: the chair moved to about a metre from the phone.
    case hands
    /// Standing beside the chair, the counter within reach.
    case standing
    /// The phone on its side, to the side of the walking path.
    case walking

    var need: SetupNeed {
        switch self {
        case .hands: return .hands
        case .walking: return .walking
        default: return .wholeBody
        }
    }
}

struct UnattendedStep: Identifiable, Hashable, Sendable {
    let kind: CheckKind
    var trial = 1
    var id: String { "\(kind.rawValue)-\(trial)" }

    var station: UnattendedStation {
        switch kind {
        case .screenTap, .spiral: return .table
        case .handMoves: return .hands
        case .armDrift, .footMoves, .tremor, .armCurl, .sitReach: return .seated
        case .walk4m, .tug: return .walking
        default: return .standing
        }
    }

    /// The live posture the test starts from (nil: either).
    var startPosture: LivePosture? {
        switch kind {
        case .chair5, .chair30, .tug, .armDrift, .handMoves, .footMoves, .tremor, .armCurl, .sitReach: return .seated
        case .balance, .walk4m, .step2min, .backScratch, .heelToeWalk: return .standing
        default: return nil
        }
    }

    /// The test is timed by the app from the video, for a person to check afterwards.
    var reviewed: Bool { [.chair5, .walk4m, .tug].contains(kind) }
}

enum UnattendedPlan {
    /// Not offered alone at all (see the file's notes).
    static let never: [CheckKind] = [.tugDual, .turn180, .tandemWalk]
    /// Only for the green tier.
    static let greenOnly: [CheckKind] = [.walk4m, .tug, .step2min, .backScratch, .heelToeWalk]
    /// The order: table, seated, standing, hands (the chair moved closer), walking (the phone moved to the path).
    static let order: [CheckKind] = [.screenTap, .spiral, .armDrift, .footMoves, .tremor, .armCurl, .sitReach,
                                     .chair30, .chair5, .balance, .heelToeWalk, .step2min, .backScratch, .handMoves, .walk4m, .tug]

    /// The tests this person can do in the unattended mode.
    static func offered(_ person: Person?, tier: UnattendedTier) -> [CheckKind] {
        let tests = CheckCatalog.offered(person)
        return order.filter { tests.contains($0) && !never.contains($0) && (tier == .green || !greenOnly.contains($0)) }
    }

    /// Ticked at the start: the SPPB's three and the TUG (green), the 30 s chair stand; the neurological ones when
    /// the module is on.
    static func suggested(_ person: Person?, tier: UnattendedTier) -> Set<CheckKind> {
        var s: Set<CheckKind> = [.chair5, .chair30, .balance]
        if tier == .green { s.formUnion([.walk4m, .tug]) }
        if person?.neuroTests == true { s.formUnion([.armDrift, .handMoves, .footMoves, .screenTap, .spiral]) }
        return s.intersection(offered(person, tier: tier))
    }

    /// The steps in station order; the 4 m walk twice (the faster counts).
    static func steps(_ kinds: Set<CheckKind>) -> [UnattendedStep] {
        var out: [UnattendedStep] = []
        for k in order where kinds.contains(k) {
            out.append(UnattendedStep(kind: k))
            if k == .walk4m { out.append(UnattendedStep(kind: k, trial: 2)) }
        }
        return out
    }

    /// Green or yellow from today's answers and the latest FRAIL result (UnattendedEligibility: anything not known
    /// counts as not met; a missing FRAIL score is no longer taken as 0).
    static func tier(fell: Bool?, unsteady: Bool?, worried: Bool?, walkingAid: Bool?, frail: (points: Int, date: Date)?,
                     now: Date = Date()) -> UnattendedTier {
        UnattendedEligibility.evaluate(fell: fell, unsteady: unsteady, worried: worried, walkingAid: walkingAid,
                                       frail: frail, now: now).tier
    }

    /// Things to have ready, for the tests chosen.
    static func checklist(_ kinds: Set<CheckKind>) -> [String] {
        var out = [tr("A stand or tripod for the phone, and the TV behind it (or the phone's own screen)"),
                   tr("A sturdy chair without armrests, its back against a wall"),
                   tr("A kitchen counter or sturdy table within reach beside the chair"),
                   tr("A clear floor: no rugs, cables or clutter; flat shoes or socks"),
                   tr("Someone who knows you are doing the tests, and the phone charging")]
        if kinds.contains(.walk4m) || kinds.contains(.tug) {
            out.append(tr("For the walks: two strips of tape 4 metres apart on a clear path, and a cone or mark 3 metres from the chair"))
        }
        if kinds.contains(.armCurl) { out.append(tr("For the arm curl: a dumbbell (2.3 kg for women, 3.6 kg for men)")) }
        if kinds.contains(.screenTap) || kinds.contains(.spiral) { out.append(tr("For the touchscreen tests: a table to sit at")) }
        out.append(tr("If you have an Apple Watch, turn on its Fall Detection: it calls for help if you fall and do not respond. MoveYears cannot call for help by itself."))
        return out
    }
}
