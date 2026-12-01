// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The Exercise tab opens on today (2026-11-28, the simpler pages): one thing to start, this week, and the ways one
// level down — every exercise (the library), and the person's own plans and routines. Foundation only: no SwiftUI,
// checked on Linux (Checks/linux/exercise_main.swift).
//
// The one thing to start, chosen from what is really on this iPhone:
//   1. the routine the person pinned ("Show first on the Exercise screen"), if it still plays;
//   2. else the weekly plan in use: its next session to start when the library can play at least one of its
//      exercises, otherwise the plan as it stands (its week is stamped, or the session has nothing that plays);
//   3. else the routine last followed, if it still plays (ExerciseLandingAction's rules, unchanged);
//   4. else the way to choose a plan — with the line about a pinned routine that is gone or empty, if there is one.
// While the library is opening, or could not be opened, nothing is offered.
//
// Pinning a routine and using a plan both ask for the top of the screen: the later choice has it. Pinning wins by
// rule 1; choosing "Use this plan" unpins (PlanDetailView), so the plan the person has just chosen is what they see.
//
// Never an exercise the app chose for the person and never a recommendation: the plan in use and the pinned routine
// are the person's own choices, and no check result is read here.

import Foundation

/// What the Exercise tab's list shows.
enum ExercisePage: String, Sendable, CaseIterable {
    /// The one thing to start, this week, and the rows that lead to the two pages below.
    case today
    /// Every exercise: the search, seated or standing, the body area, My exercises.
    case library
    /// The weekly plans and My routines.
    case mine
}

/// The weekly plan in use, as today's card sees it.
struct ExerciseTodayPlan: Equatable, Sendable {
    /// The next session of this week (0-based); nil when every session is stamped.
    let next: Int?
    /// How many exercises of that session the library can play (0 without a next session).
    let playable: Int
}

enum ExerciseTodayAction: Equatable, Sendable {
    /// Nothing offered (the library is opening or failed; the page says which).
    case none
    /// Start this session of the plan in use.
    case planSession(Int)
    /// Start the pinned routine, or open the one last followed.
    case routine(ExerciseLandingRoutine, pinned: Bool)
    /// The plan in use, with nothing to start: the week is stamped, or the next session has nothing that plays.
    case plan
    /// No plan in use and no routine to offer: choose a plan.
    case choosePlan(note: ExerciseLandingNote?)

    static func choose(plan: ExerciseTodayPlan?, landing: ExerciseLandingAction) -> ExerciseTodayAction {
        /// The plan in use: its next session if something of it plays, else the plan as it stands.
        func inUse(_ plan: ExerciseTodayPlan) -> ExerciseTodayAction {
            if let next = plan.next, plan.playable > 0 { return .planSession(next) }
            return .plan
        }
        switch landing {
        case .none:
            return .none
        case .startPinned(let r):
            return .routine(r, pinned: true)
        case .openLast(let r):
            return plan.map(inUse) ?? .routine(r, pinned: false)
        case .explore(let note):
            return plan.map(inUse) ?? .choosePlan(note: note)
        }
    }

    /// Whether the card has a button that starts something (the page then needs no second prominent action).
    var starts: Bool {
        switch self {
        case .planSession, .routine: return true
        case .none, .plan, .choosePlan: return false
        }
    }
}
