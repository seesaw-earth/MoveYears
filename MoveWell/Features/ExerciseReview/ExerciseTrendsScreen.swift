// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The recorded exercises' trends as a screen: the album's videos that the recorded exercise filmed and that have their
// measures (Memory.exerciseMeasures), given to ExerciseTrendsView. Reached from the Exercise tab ("Movement trends") and
// from Progress. Videos analysed before the measures existed are measured now, in the background.

import SwiftUI

struct ExerciseTrendsScreen: View {
    @EnvironmentObject private var store: LocalStore
    /// Shown as a sheet of its own (from the Exercise tab): a Done button closes it.
    var done: (() -> Void)? = nil

    var body: some View {
        let samples: [ExerciseTrendSample] = store.album.memories.compactMap { m in
            guard m.exercise != nil, let summary = m.exerciseMeasures, !m.needsDate else { return nil }
            return ExerciseTrendSample(id: m.id, date: m.date, summary: summary)
        }
        ScrollView {
            ExerciseTrendsView(samples: samples) { id in MemoryDetailView(memoryID: id) }
                .padding()
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
        }
        .background(Color.mgPaper)
        .navigationTitle(tr("Movement trends"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let done {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Done"), action: done) }
            }
        }
        .onAppear { store.backfillExerciseMeasures() }
    }
}
