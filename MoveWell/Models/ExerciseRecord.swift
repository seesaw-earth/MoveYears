// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Recorded exercise (Pose Control and 3D Exercise plan §8, §11): what was recorded while the person followed the
// figure, apart from the exercise library (pure reference content) and apart from the standard tests. Only in the
// recorded mode the person chose; ordinary Follow Along records nothing.
//
//   ExerciseSessionRecord (one session, the routine as it was, the choices made)
//     └─ ExerciseAttemptRecord (one exercise started by the person)
//          └─ RecordingSegmentRecord (one video file; more than one after a pause or a split)
//               └─ MovementWindow (when the exercise ran, in the file's own time, and how its demonstrations were
//                  timed: the labels of the video's time — lead-in, demonstration 1, 2, 3 …, tail)
//
// Each segment's video is a Memory of the album with the same ID (Memory.exercise links back), registered once
// (LocalStore.registerRecording) and analysed later with a pinned InstantHMR configuration (Memory.analysisPin).
// Records are JSON files of their own (`exercise-session-<id>.json`, Services/ExerciseSessionStore.swift), written
// atomically; deleting a routine never deletes them. Descriptive only: nothing here is scored, graded or sent to the doctor's report.

import Foundation

/// The plan a recorded exercise was followed in: kept with the session and with each of its videos, with the plan's
/// name as it was (a plan changed, renamed or deleted later does not change what a video was recorded for).
struct PlanOrigin: Codable, Hashable, Sendable {
    var planID: String
    /// The session's place in the plan, from 0.
    var session: Int
    var planName: String
}

/// A video's place in a recorded exercise session (Memory.exercise).
struct ExerciseLink: Codable, Hashable, Sendable {
    var sessionID: UUID
    var attemptID: UUID
    var segmentID: UUID
    /// motions.json's ID of the exercise shown.
    var exerciseID: String
    /// The weekly plan the session was a part of (nil: none, and in links made before plans were kept).
    var plan: PlanOrigin? = nil
}

/// The analysis a video was saved for, fixed when it was saved (Memory.analysisPin): the queue uses it instead of the
/// engine chosen in Settings, and never passes another engine's result off as it.
struct PinnedAnalysis: Codable, Hashable, Sendable {
    enum Purpose: String, Codable, Sendable {
        /// A recorded exercise: descriptive movement review, never a score.
        case exerciseMovementReview
    }

    enum Blocked: String, Codable, Sendable {
        /// The InstantHMR configuration asked for cannot run in this build (its model is not in the app).
        case modelUnavailable
        /// It was asked for but another engine ran (the model failed to load): nothing was kept as 3D.
        case otherEngineRan
    }

    var purpose: Purpose
    /// InstantHMR's estimator ID (HMRConfig.estimatorID) when the video was saved.
    var estimatorID: String
    var pinnedAt: Date
    /// Why the analysis waits (nil: it may run). Cleared when the configuration can run again.
    var blocked: Blocked?
}

/// Why a segment's file ended.
enum SegmentEnd: String, Codable, Sendable {
    /// The exercise's demonstrations ended (or the person skipped on).
    case completed
    /// The person paused: the segment is kept as a part.
    case paused
    /// A call, the app leaving the front, the TV going, the camera interrupted.
    case interrupted
    /// The file reached its longest length; a new segment followed.
    case split
    /// The person ended the session.
    case ended
    /// The camera never confirmed that recording had started.
    case didNotStart
    /// Saving failed (no space, an unreadable file).
    case failed
}

/// One video file of an attempt.
struct RecordingSegmentRecord: Codable, Hashable, Sendable, Identifiable {
    /// Also the Memory's ID once registered.
    let id: UUID
    var fileName: String
    /// Host-clock seconds of the file's first frame, and whether that is the frame's own time (iOS 18) or the
    /// moment the recording began.
    var startHost: Double?
    var startExact: Bool = false
    var endHost: Double?
    var end: SegmentEnd?
    var status: Status = .recording
    /// The capture as configured (not measured: VideoAnalyzer reads the file's own rate).
    var preset: String = "hd1280x720"
    var nominalFPS: Int = 30
    var landscape = false
    /// The lens and picture (CaptureLens.swift; nil in records written before it was kept).
    var lens: CaptureLens?
    /// When the exercise itself ran, in seconds of this file (the lead-in before it and the tail after it are not).
    var movement: [MovementWindow] = []

    enum Status: String, Codable, Sendable {
        case recording, saving, saved, kept, failed
        /// The file held no exercise (the movement never began in it) and was removed.
        case discarded
    }
}

/// When the exercise ran, within a file.
struct MovementWindow: Codable, Hashable, Sendable {
    var start: Double
    var end: Double?
    /// Where the boundaries come from: the session's Begin and the end of its demonstrations, on the host clock
    /// mapped to the file by its start time.
    var source: String = "session"
    /// "exact" when the file's first frame time is known, "estimated" otherwise.
    var clock: String
    // How the demonstrations ran in this window (optional: records written before they were kept have none).
    /// One demonstration at rate 1, in seconds (motions.json `duration_s`), and the rate they played at.
    var cycleSeconds: Double?
    var rate: Double?
    /// Seconds into the exercise's demonstrations when the window began (0, or where a paused exercise went on).
    var position: Double?
    /// Demonstrations the exercise plays in all.
    var cycles: Int?

    /// The demonstrations within this window, in the file's time: which one (from 1), from when to when. Empty
    /// without the timing. A window that began part-way (after a pause) starts with the rest of that demonstration.
    func demonstrations(until fileEnd: Double? = nil) -> [DemonstrationSpan] {
        guard let cycle = cycleSeconds, cycle > 0, let rate, rate > 0 else { return [] }
        let stop = end ?? fileEnd ?? start
        guard stop > start else { return [] }
        let p0 = max(0, position ?? 0)
        var out: [DemonstrationSpan] = []
        var k = Int((p0 / cycle + 1e-9).rounded(.down))
        var t = start
        while t < stop - 1e-6 {
            if let cycles, k >= cycles { break }
            // The file time at which demonstration k ends.
            let next = start + (Double(k + 1) * cycle - p0) / rate
            let to = min(stop, next)
            if to - t > 1e-6 { out.append(DemonstrationSpan(number: k + 1, start: t, end: to)) }
            t = next
            k += 1
        }
        return out
    }
}

/// One demonstration of an exercise within a video: its number (from 1) and when it played, in the file's time.
struct DemonstrationSpan: Equatable, Hashable, Sendable {
    var number: Int
    var start: Double
    var end: Double
}

struct ExerciseAttemptRecord: Codable, Hashable, Sendable, Identifiable {
    let id: UUID
    let exerciseID: String
    /// Its place in the session (from 0).
    let ordinal: Int
    var cycles: Int
    var startedAt: Date
    var status: Status = .running
    var segments: [RecordingSegmentRecord] = []
    /// The person's own "I did this" (the summary), apart from what played and what was recorded.
    var confirmedDone: Bool?

    enum Status: String, Codable, Sendable {
        case running, completed, skipped, stopped
    }
}

struct ExerciseSessionRecord: Codable, Hashable, Sendable, Identifiable {
    static let schemaVersion = 1
    var schema = ExerciseSessionRecord.schemaVersion
    let id: UUID
    var startedAt: Date
    var endedAt: Date?
    /// The routine as it was (a routine changed or deleted later does not change this record).
    var title: String
    var items: [Item]
    var pace: String
    /// "recorded": the person chose to record.
    var captureMode: String = "recorded"
    /// The session ran on by itself from one exercise to the next (nil in records written before that existed).
    var continuous: Bool?
    /// The weekly plan this session was a part of (nil: none): its videos are filed under it in the album.
    var plan: PlanOrigin?
    /// "tv-accessory", "tv-scene" or "phone".
    var display: String?
    var interaction: InteractionProfileSnapshot?
    var attempts: [ExerciseAttemptRecord] = []
    var status: Status = .open
    /// State changes and accepted or refused commands (bounded; never frames).
    var events: [Event] = []

    struct Item: Codable, Hashable, Sendable {
        var exerciseID: String
        var cycles: Int
        var cycleSeconds: Double
        var restSeconds: Int
    }

    struct Event: Codable, Hashable, Sendable {
        var at: Date
        var what: String
    }

    enum Status: String, Codable, Sendable {
        case open, finished, interrupted
    }

    static let maxEvents = 400

    mutating func log(_ what: String, at: Date = Date()) {
        events.append(Event(at: at, what: what))
        if events.count > Self.maxEvents { events.removeFirst(events.count - Self.maxEvents) }
    }

    /// The segment with this ID, wherever it is.
    func segment(_ id: UUID) -> (attempt: Int, segment: Int)? {
        for (a, attempt) in attempts.enumerated() {
            if let s = attempt.segments.firstIndex(where: { $0.id == id }) { return (a, s) }
        }
        return nil
    }

    func link(for segmentID: UUID) -> ExerciseLink? {
        guard let (a, _) = segment(segmentID) else { return nil }
        return ExerciseLink(sessionID: id, attemptID: attempts[a].id, segmentID: segmentID, exerciseID: attempts[a].exerciseID, plan: plan)
    }
}

/// The interaction choices of a session, as recorded (no health data).
struct InteractionProfileSnapshot: Codable, Hashable, Sendable {
    var hand: String
    var dwell: Double
    var raise: Double
    var mirrored: Bool
}
