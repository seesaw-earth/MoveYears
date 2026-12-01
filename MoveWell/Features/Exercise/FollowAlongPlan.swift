// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// What Follow Along plays, as the person set it up (one exercise, or a routine). Foundation only, so the scene's
// exercise workspace (ExerciseWorkspaceState) and its checks build without SwiftUI; the setup and the session screens
// are in FollowAlongViews.swift.

import Foundation

/// What to follow: one exercise or a routine, as the person set it up.
struct FollowAlongPlan: Identifiable {
    let id = UUID()
    let title: String
    let exercises: [Exercise]
    var cycles: [Int]
    var restSeconds: Int
    var pace: FollowAlongPace
    /// A routine: its list, demonstrations and rest are changed in the routine, not here.
    let isRoutine: Bool
    /// The person chose to be filmed while following (Features/RecordedExercise; experimental, off unless Settings
    /// turn it on, and off by default each time).
    var recorded = false
    /// The routine this plan comes from: kept as the Exercise screen's last routine once the session begins.
    var routineID: UUID? = nil
    /// Several exercises in a row: after the first, each starts by itself when the rest before it ends (the person's
    /// choice in the setup, kept between sessions; FollowAlongEngine.continuous). Nothing to choose for one exercise.
    var continuous = FollowAlong.continuousDefault
    /// A session of a weekly plan (ExercisePlans.swift): which plan and which of its sessions, so that the person's
    /// own stamp at the end can tick it off this week. Nil: an exercise or a routine on its own.
    var planSession: PlanSessionRef? = nil
    /// The weekly plan's name, when this is one of its sessions (a recorded session's videos are filed under it).
    var planName: String? = nil

    /// What the engine is given: continuous only when there is more than one exercise.
    var playsContinuously: Bool { continuous && exercises.count > 1 }

    var items: [FollowAlongItem] {
        zip(exercises, cycles).map { FollowAlongItem(exerciseID: $0.id, cycleSeconds: $0.durationSeconds, cycles: $1, restSeconds: restSeconds) }
    }

    static func single(_ e: Exercise) -> FollowAlongPlan {
        FollowAlongPlan(title: e.name.current, exercises: [e], cycles: [ExerciseRoutine.defaultCycles], restSeconds: 0,
                        pace: .normal, isRoutine: false)
    }

    @MainActor static func routine(_ r: ExerciseRoutine, library: ExerciseLibrary) -> FollowAlongPlan {
        let s = library.session(for: r)
        return FollowAlongPlan(title: r.name, exercises: s.exercises, cycles: s.items.map(\.cycles), restSeconds: r.restSeconds,
                               pace: r.pace, isRoutine: true, routineID: r.id)
    }

    /// One session of a weekly plan (ExercisePlans.swift): its exercises the library still has, in the plan's order.
    @MainActor static func session(_ index: Int, of plan: ExercisePlan, library: ExerciseLibrary) -> FollowAlongPlan {
        let items = plan.items(index) { library.exercise($0)?.durationSeconds }
        var p = FollowAlongPlan(title: tr("%1$@ · %2$@", plan.name, ExercisePlans.sessionTitle(plan, index)),
                                exercises: items.compactMap { library.exercise($0.exerciseID) }, cycles: items.map(\.cycles),
                                restSeconds: plan.restSeconds, pace: plan.pace, isRoutine: true)
        p.planSession = PlanSessionRef(planID: plan.id, session: index)
        p.planName = plan.name
        return p
    }
}
