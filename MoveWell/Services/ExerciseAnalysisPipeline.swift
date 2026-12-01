// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// From a recorded exercise's stored 3D track and its session's record to the exercise's measures
// (MoveWell/ExerciseAnalysis). Only for videos the recorded exercise filmed (Memory.exercise): the session's record says
// which exercise it is and when its demonstrations played, and the pinned InstantHMR analysis gives the 3D keypoints.
// Called off the main actor after each analysis pass and when the review opens; Foundation only.

import Foundation

enum ExerciseAnalysisPipeline {
    /// The keypoints the measures read, in InstantHMR's MHR70.
    static let mhr: [(ExercisePoseSeries.Joint, Int)] = [
        (.nose, MHR70.nose), (.leftEar, MHR70.leftEar), (.rightEar, MHR70.rightEar),
        (.leftShoulder, MHR70.leftShoulder), (.rightShoulder, MHR70.rightShoulder),
        (.leftElbow, MHR70.leftElbow), (.rightElbow, MHR70.rightElbow),
        (.leftWrist, MHR70.leftWrist), (.rightWrist, MHR70.rightWrist),
        (.leftHip, MHR70.leftHip), (.rightHip, MHR70.rightHip),
        (.leftAcromion, MHR70.leftAcromion), (.rightAcromion, MHR70.rightAcromion),
    ]

    static func series(hmr t: HMRTrack) -> ExercisePoseSeries {
        var points = [[EVec]](repeating: [EVec](repeating: EV.nan, count: t.count), count: ExercisePoseSeries.Joint.allCases.count)
        for i in 0..<t.count where t.valid[i] {
            for (joint, k) in mhr {
                let p = t.point3D(i, k)
                points[joint.rawValue][i] = EVec(Double(p.x), Double(p.y), Double(p.z))
            }
        }
        return ExercisePoseSeries(times: t.times, points: points)
    }

    /// When the exercise ran in a video, from its session's record (nil: no record, or the video is not in it).
    static func windows(for link: ExerciseLink) -> [MovementWindow]? {
        guard let record = ExerciseSessionStore.load(link.sessionID), let (a, s) = record.segment(link.segmentID) else { return nil }
        return record.attempts[a].segments[s].movement
    }

    /// The labels of a video's time (lead-in, each demonstration, tail), from the record alone: they need no analysis.
    static func labels(for link: ExerciseLink, duration: Double) -> [ExerciseTimeLabel] {
        ExerciseMovementAnalyzer.labels(windows: windows(for: link) ?? [], duration: duration)
    }

    /// The exercise's measures in a video, with the curves for the review. Nil without a 3D track with the person in
    /// it, without the session's record, or when the person was not tracked during the exercise.
    static func analysis(memoryID id: UUID, link: ExerciseLink, duration: Double) -> ExerciseMovementAnalysis? {
        guard let track = HMRTrack.load(memoryID: id), track.detectedCount > 0,
              let windows = windows(for: link), !windows.isEmpty else { return nil }
        return ExerciseMovementAnalyzer.analyse(series(hmr: track), exerciseID: link.exerciseID, windows: windows, duration: duration)
    }

    /// What is kept with the video: the measures, or — when there are none to give — a summary that says so (no
    /// measures, nothing tracked), so that the video is not analysed for them again and again.
    static func summary(memoryID id: UUID, link: ExerciseLink, duration: Double) -> ExerciseMeasureSummary {
        analysis(memoryID: id, link: link, duration: duration)?.summary
            ?? ExerciseMeasureSummary(exerciseID: link.exerciseID, measures: [], tracked: 0, demonstrations: 0, seconds: 0,
                                      source: ExerciseMovementAnalyzer.source)
    }
}
