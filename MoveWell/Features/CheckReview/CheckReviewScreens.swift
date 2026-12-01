// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The store-facing parts of the neurological tests' review (left to Xcode; the views they wrap are checked on Linux):
// the card under a test's video, which loads the parts' curves from the video's tracks off the main actor, and the
// "Movement record" screen, which lists the album's neurological tests by date.

import SwiftUI

/// Under a neurological test's video: CheckMovementPanel with its curves.
struct CheckMovementCard: View {
    let record: CheckRecord
    let memory: Memory
    let analysing: Bool
    let clock: PlayerClock
    let playSegment: (Double, Double) -> Void

    @State private var tracks: [NeuroPartTrack] = []

    /// Reload when the analysis writes a new track or a new estimate.
    private struct LoadKey: Hashable {
        var pose: String?
        var stage: AnalysisStage?
        var estimate: Date?
    }

    var body: some View {
        CheckMovementPanel(record: record, duration: memory.duration, analysing: analysing, clock: clock, tracks: tracks, playSegment: playSegment)
            .task(id: LoadKey(pose: memory.poseStorage, stage: memory.analysisStage, estimate: record.video?.generatedAt)) {
                let id = memory.id, aspect = memory.aspectRatio, segments = record.conditions?.segments ?? []
                let kind = record.kind
                // The arm examination and the foot movements are read from the body's track, the hand movements from
                // the hand points (which exist once the hand pass has run). The other tests have no curve.
                guard kind == .armDrift || kind == .footMoves || kind == .handMoves, !segments.isEmpty else {
                    tracks = []
                    return
                }
                tracks = await Task.detached(priority: .userInitiated) { () -> [NeuroPartTrack] in
                    if kind == .handMoves {
                        return HandTrack.load(memoryID: id).map { NeuroTracks.tracks(hands: $0.series, segments: segments) } ?? []
                    }
                    return AssessmentPipeline.series(memoryID: id, aspect: aspect).map { NeuroTracks.tracks($0, segments: segments) } ?? []
                }.value
            }
    }
}

/// "Movement record": the neurological tests by date.
struct NeuroTimelineScreen: View {
    @EnvironmentObject private var store: LocalStore

    var body: some View {
        ScrollView {
            NeuroTimelineView(records: store.checks) { entry in
                CheckResultView(recordID: entry.id)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Color.mgPaper)
        .navigationTitle(tr("Movement record"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { store.backfillNeuroExtras() }
    }
}
