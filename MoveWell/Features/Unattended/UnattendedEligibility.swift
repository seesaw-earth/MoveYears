// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Which tier of the unattended mode a person gets today (UnattendedPlan), from conditions that are each met, not
// met, or not known. Green — the walks on one's own too — only when every condition is known to be met: no fall in
// the past 12 months, not unsteady, not worried about falling, no walking aid, and a FRAIL score below 3 from the
// past 90 days. An unanswered question, or no FRAIL result recent enough, is not evidence of low risk, so it counts
// as not met (yellow), and the start screen says what is missing. Before, an absent FRAIL score counted as 0.
//
// The conditions are MoveWell's own conservative rule (see UnattendedPlan's notes), not a published cut-off; the
// 90-day window is the app's existing one for results that belong together (CheckSummary.combineWindow). Both are
// for clinical review before the unattended mode is released. Yellow is not a safety guarantee either: the manual
// Stop, the restrictions and "someone who knows you are doing the tests" stay. Foundation only
// (Checks/linux/reliability_gates.swift).

import Foundation

/// Green: the walks on one's own too; yellow: only the tests beside the chair and the counter (UnattendedPlan).
enum UnattendedTier: String, Sendable {
    case green, yellow
}

enum ConditionState: String, Codable, Sendable {
    case satisfied, notSatisfied, unknown
}

enum UnattendedCondition: String, CaseIterable, Codable, Sendable {
    case noFallInPastYear, notUnsteady, notWorriedAboutFalling, noWalkingAid, frailBelowThree
}

struct UnattendedEligibility: Equatable, Sendable {
    var states: [UnattendedCondition: ConditionState]

    /// How long a FRAIL result counts for the tier.
    static let frailValidFor: TimeInterval = 90 * 86_400

    /// Green only when every condition is known to be met.
    var tier: UnattendedTier {
        UnattendedCondition.allCases.allSatisfy { states[$0] == .satisfied } ? .green : .yellow
    }

    /// The conditions not known (in their order), which keep the tier yellow until answered.
    var unknown: [UnattendedCondition] {
        UnattendedCondition.allCases.filter { (states[$0] ?? .unknown) == .unknown }
    }

    /// From today's answers (nil: not answered) and the latest FRAIL result, if any.
    static func evaluate(fell: Bool?, unsteady: Bool?, worried: Bool?, walkingAid: Bool?,
                         frail: (points: Int, date: Date)?, now: Date = Date()) -> UnattendedEligibility {
        func no(_ answer: Bool?) -> ConditionState {
            answer.map { $0 ? .notSatisfied : .satisfied } ?? .unknown
        }
        var frailState = ConditionState.unknown
        if let frail, frail.date <= now, now.timeIntervalSince(frail.date) <= frailValidFor {
            frailState = frail.points < 3 ? .satisfied : .notSatisfied
        }
        return UnattendedEligibility(states: [
            .noFallInPastYear: no(fell),
            .notUnsteady: no(unsteady),
            .notWorriedAboutFalling: no(worried),
            .noWalkingAid: no(walkingAid),
            .frailBelowThree: frailState,
        ])
    }
}
