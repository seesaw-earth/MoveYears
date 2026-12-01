// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// Stand-ins for the TV screen and the recorded exercise as the Exercise tab reaches them, for
// Checks/linux/exercise-ui-typecheck.sh only (exercise_standins.swift, with the TV screen's `connected`, is shared
// with touch-ui-typecheck.sh, which does not compile the Exercise tab). The real ones are type-checked by
// Checks/linux/recorded-ui-typecheck.sh.
import SwiftUI

/// Live/TVDisplay.swift: the rest of what Follow Along reaches.
extension TVDisplay {
    var onPhone: Bool { false }
    var content: TVContent { .idle }
    func show(_ content: TVContent) {}
    func clear(_ owner: AnyObject) {}
    func usePhone() {}
    func useTV() {}
}
enum TVReady: String, Sendable { case tests, exercise }
enum TVContent {
    case idle
    case followAlong(FollowAlongSession)
    func holds(_ object: AnyObject) -> Bool { false }
}
extension View {
    func tvAccessory(_ ready: TVReady) -> some View { self }
}

/// Features/RecordedExercise/RecordedExerciseViews.swift
struct RecordedExerciseRunView: View {
    @ObservedObject var follow: FollowAlongSession
    let plan: FollowAlongPlan
    @ObservedObject var notes: ExerciseNotes
    var onStamped: () -> Void = {}
    let onClose: () -> Void
    var body: some View { EmptyView() }
}

/// Features/RecordedExercise/RecordedExerciseViews.swift: the summary's card of what was filmed.
struct RecordedSummaryBanner: View {
    let status: ExerciseRecordingStatus?
    var body: some View { EmptyView() }
}

/// Features/ExerciseMirror: Follow Along's live picture (the camera; type-checked in recorded-ui-typecheck.sh).
@MainActor final class ExerciseMirror: ObservableObject {
    static let showKey = "exercise.followAlong.showMe"
    static let showDefault = true
    @Published private(set) var denied = false
    func start() {}
    func stop() {}
}
struct ExerciseMirrorView: View {
    @ObservedObject var mirror: ExerciseMirror
    var body: some View { EmptyView() }
}
