// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The Exercise tab's one prominent action, chosen from what is really on this iPhone (UX roadmap 1.1). Foundation
// only: no SwiftUI, checked on Linux (Checks/linux/exercise_main.swift).
//
//   1. The routine the person pinned ("Show first on the Exercise screen"), if it still has an exercise that plays
//      → Start my routine (the usual Follow Along setup; nothing starts, and the camera never starts, by itself).
//   2. Else the routine they last followed, if it still plays → Open last routine, with its name shown.
//   3. Else → Explore exercises: the list and the search below. If the pinned routine was deleted or has nothing
//      left that plays, a line says so instead of a dead button.
// While the library is still opening, or could not be opened, nothing is promoted.
//
// Never a routine the app made up, never a medical recommendation, never a duration that was not computed from the
// routine's playable exercises. "Return to a paused session" is not offered: no session outlives its screen yet.
//
// Only two routine IDs are kept, in their own keys: the pinned one and the last one followed. They are checked against
// the routines each time, so a stale ID only ever falls through to the next rule.

import Foundation

/// A routine as the landing sees it: its ID, its name and how many of its exercises the library can play.
struct ExerciseLandingRoutine: Equatable, Sendable {
    let id: UUID
    let name: String
    let playable: Int
}

/// Why the pinned routine is not offered.
enum ExerciseLandingNote: Equatable, Sendable {
    /// It is no longer on this iPhone.
    case pinnedGone
    /// None of its exercises can play (all removed from it, or no longer in the library).
    case pinnedEmpty(name: String)
}

enum ExerciseLandingLibrary: Sendable { case loading, ready, failed }

enum ExerciseLandingAction: Equatable, Sendable {
    /// Nothing promoted (the library is opening or failed; the list says which).
    case none
    case startPinned(ExerciseLandingRoutine)
    case openLast(ExerciseLandingRoutine)
    case explore(note: ExerciseLandingNote?)

    static func choose(pinned: UUID?, lastUsed: UUID?, routines: [ExerciseLandingRoutine],
                       library: ExerciseLandingLibrary) -> ExerciseLandingAction {
        guard library == .ready else { return .none }
        func find(_ id: UUID?) -> ExerciseLandingRoutine? { id.flatMap { id in routines.first { $0.id == id } } }
        var note: ExerciseLandingNote?
        if let pinned {
            if let r = find(pinned) {
                if r.playable > 0 { return .startPinned(r) }
                note = .pinnedEmpty(name: r.name)
            } else {
                note = .pinnedGone
            }
        }
        if let r = find(lastUsed), r.playable > 0 { return .openLast(r) }
        return .explore(note: note)
    }

    /// The routine the action opens, if any.
    var routineID: UUID? {
        switch self {
        case .startPinned(let r), .openLast(let r): return r.id
        case .none, .explore: return nil
        }
    }
}

/// The two kept routine IDs (UserDefaults, apart from the routines themselves and from any health data).
enum ExerciseLandingMarks {
    static let pinnedKey = "exercise.landing.pinnedRoutine"
    static let lastKey = "exercise.landing.lastRoutine"

    static func pinned(_ defaults: UserDefaults = .standard) -> UUID? { defaults.string(forKey: pinnedKey).flatMap(UUID.init(uuidString:)) }
    static func lastUsed(_ defaults: UserDefaults = .standard) -> UUID? { defaults.string(forKey: lastKey).flatMap(UUID.init(uuidString:)) }

    /// "Show first on the Exercise screen": one routine at most; nil unpins.
    static func pin(_ id: UUID?, _ defaults: UserDefaults = .standard) {
        if let id { defaults.set(id.uuidString, forKey: pinnedKey) } else { defaults.removeObject(forKey: pinnedKey) }
    }

    /// The person started following this routine (the session began, not just the setup).
    static func recordUsed(_ id: UUID, _ defaults: UserDefaults = .standard) {
        defaults.set(id.uuidString, forKey: lastKey)
    }

    /// The routine was deleted: neither key points at it any more.
    static func forget(_ id: UUID, _ defaults: UserDefaults = .standard) {
        if pinned(defaults) == id { defaults.removeObject(forKey: pinnedKey) }
        if lastUsed(defaults) == id { defaults.removeObject(forKey: lastKey) }
    }
}
