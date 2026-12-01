// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The Exercise tab's working context, owned by the scene (RootView) above the language identity boundary (UX
// roadmap 2.1, 2.3): the page shown (today, the library, the person's plans and routines), what is selected, the search, seated or standing, the body area, the library, the person's marks,
// routines and weekly plans — and the Follow Along cover with its session. Switching tabs or the app's language redraws the tab but
// no longer empties the search, drops the selection, reloads the library or ends a session that is running.
//
// In memory only: nothing here is written to disk (the routines and marks keep their own storage). A selected ID is
// checked against the library and the routines before it is shown (`validate`), so a deleted routine falls back to the
// list. A process that is killed loses this context, as it should: no session or timer is brought back.

import Foundation
import Combine

@MainActor final class ExerciseWorkspaceState: ObservableObject {
    let library = ExerciseLibrary()
    let notes = ExerciseNotes()
    let routines = ExerciseRoutines()
    let plans = ExercisePlans()

    /// An exercise's motions.json id, or a routine's tag (ExerciseRoutine.tag).
    @Published var selection: String?
    @Published var query = ""
    @Published var position: ExercisePosition?
    @Published var area: ExerciseArea?
    /// What the list shows: today (the one thing to start), the library, or the person's plans and routines
    /// (ExercisePage). Back on today after a relaunch; kept across tab switches and language changes like the rest.
    @Published var page: ExercisePage = .today
    /// The Follow Along cover (setup, then the session), presented by the scene so a redraw never ends a session.
    @Published var followAlong: FollowAlongPlan?

    var filtering: Bool { position != nil || area != nil || !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Opens the setup of a plan. One cover at a time: a second request while one is open is dropped.
    func startFollowAlong(_ plan: FollowAlongPlan) {
        guard followAlong == nil else { return }
        Perf.event("UX action accepted")
        followAlong = plan
    }

    /// Opens one of the pages below today, or returns to today. Leaving the library clears nothing: its search and
    /// filters are there again when it is opened.
    func show(_ page: ExercisePage) {
        guard self.page != page else { return }
        Perf.event("UX action accepted")
        self.page = page
    }

    /// A selection that no longer exists (a deleted routine, an exercise gone from the library) returns to the list.
    func validate() {
        guard let s = selection else { return }
        if let id = ExerciseRoutine.id(fromTag: s) {
            if routines.routine(id) == nil { selection = nil }
        } else if !library.exercises.isEmpty, library.exercise(s) == nil {
            selection = nil
        }
    }
}
