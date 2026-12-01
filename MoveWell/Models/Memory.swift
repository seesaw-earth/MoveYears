// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

struct Moment: Identifiable, Codable, Hashable {
    var id = UUID()
    var memoryID: UUID
    var title: String
    var date: Date
    var start: Double
    var end: Double
    var note: String = ""
    var thumbnail: String?
}

/// How the person was positioned in the recording (kept from MoveGrow's recorder; MoveWell's tests set it from the
/// test: standing, walking or sitting).
enum RecordingContext: String, Codable, CaseIterable, Identifiable {
    case supine, prone, held, sitting, standing, walking, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .supine: return tr("Lying on the back")
        case .prone: return tr("Lying on the front")
        case .held: return tr("With help")
        case .sitting: return tr("Sitting")
        case .standing: return tr("Standing")
        case .walking: return tr("Walking")
        case .other: return tr("Other position")
        }
    }
}

/// How still the phone was during a recording made in the app, from its motion sensors. Kept with
/// the video so that movement of the camera can later be told apart from movement of the person.
struct CaptureSteadiness: Codable, Hashable, Sendable {
    /// Share of the recording during which the phone counted as still (0…1).
    var steadyFraction: Double
    /// Mean and largest rotation rate of the phone, in radians per second.
    var meanRotationRate: Double
    var peakRotationRate: Double
    /// Motion samples the figures are based on (about 10 per second).
    var samples: Int
}

/// Analysis progress persisted with the memory.
enum AnalysisStage: String, Codable, Hashable {
    /// 15 fps pass done: summary, suggestions and posture checks are available.
    case quick
    /// Full-rate pass done (or not needed): rhythm checks are available too.
    case complete
}

struct Memory: Identifiable, Codable, Hashable {
    var id: UUID
    var date: Date
    var title: String
    var duration: Double
    var filename: String
    var thumbnail: String?
    var favorite = false
    var note = ""
    var report: MovementReport?
    var analysisError: String?
    var poseEstimator: String?
    var poseProcessing: String?
    var milestoneSuggestions: [MilestoneSuggestion]?
    // v1.1 additions — all optional so v1.0 albums decode unchanged.
    var contextTag: RecordingContext?
    var analysisStage: AnalysisStage?
    var motor: MotorSummary?
    var videoFPS: Double?
    var aspectRatio: Double?
    /// "mgpose1" once binary pose tracks exist; nil means legacy JSON (or none yet).
    var poseStorage: String?
    /// Older recordings get the detailed (full-rate) pass only when the parent asks for it.
    var detailDeferred: Bool?
    /// Kinematics summary for the Growth tab's across-video trends.
    var kinematics: SessionKinematics?
    // v1.2 dates (see VideoDate.swift). `date` stays the resolved date everything else uses.
    /// The date found automatically (recording time, the video's metadata, or the import time).
    var capturedDate: Date?
    /// How `capturedDate` was found; nil for older memories (treated as the filming date).
    var dateOrigin: DateOrigin?
    /// The parent's own date, when they set one.
    var dateSetting: DateSetting?
    // Later additions — optional, so older albums decode unchanged.
    /// Marked as a video to show the doctor. Never set by the analysis.
    var forDoctor: Bool?
    /// How still the phone was while this was recorded in the app (nil for imported videos).
    var steadiness: CaptureSteadiness?
    /// The lens and picture it was filmed with in the app (CaptureLens.swift; nil for imported and older videos).
    var lens: CaptureLens?
    /// MoveWell: the standard test this video recorded (Album.checks), if any.
    var checkID: UUID?
    /// When analysing it again failed and its earlier analysis was put back (Services/AnalysisSafekeeping.swift):
    /// no automatic re-analysis after that (an engine update would otherwise retry at every launch) until the person
    /// asks for one.
    var reanalysisFailedAt: Date?
    /// A new value each time an analysis of this video is committed (its quick pass or migration saved). A kept
    /// earlier analysis is dropped as superseded only when this differs from the generation it was kept with
    /// (AnalysisSafekeeping.recovery). nil for results saved before generations existed.
    var analysisGeneration: UUID?
    /// A recorded exercise's video: its session, exercise and segment (Models/ExerciseRecord.swift). Never a test.
    var exercise: ExerciseLink?
    /// The analysis fixed when the video was saved (a recorded exercise: InstantHMR 3D). The queue follows it rather
    /// than the engine chosen in Settings, and holds the video with a reason rather than run another engine.
    var analysisPin: PinnedAnalysis?
    /// A recorded exercise's video, once analysed: the exercise's own measures — how far the head turned, how high the
    /// arms went — demonstration by demonstration (MoveWell/ExerciseAnalysis). Experimental video estimates: never
    /// scored, never compared with a norm, not in the report for the doctor. Nil until analysed, and for other videos.
    var exerciseMeasures: ExerciseMeasureSummary?

    var durationLabel: String { clock(duration) }
    /// Videos have no title of their own until the parent gives one ("A little moment" in older albums).
    var hasOwnTitle: Bool { !title.isEmpty && title != "A little moment" }
    var displayTitle: String { hasOwnTitle ? title : tr("A little moment") }
    var context: RecordingContext { contextTag ?? .other }
    var hasPoseData: Bool { poseStorage != nil || report != nil }
}
struct MovementEvent: Identifiable, Codable, Hashable {
    var id = UUID()
    var limb: String
    var start: Double
    var end: Double
    var title: String { "\(limb) movement" }
}
struct LimbSummary: Identifiable, Codable, Hashable {
    var name: String
    var observedSeconds: Double
    var activeSeconds: Double
    var medianSpeed: Double
    var angleRange: Double?
    var id: String { name }
    var activeFraction: Double? { observedSeconds >= 3 ? activeSeconds / observedSeconds : nil }
}
struct MovementReport: Codable, Hashable {
    var version: Int = 1
    var generatedAt = Date()
    var duration: Double
    var limbs: [LimbSummary]
    var headVisibleSeconds: Double
    var fullBodySeconds: Double
    var events: [MovementEvent]
    var summary: String
    var qualityNote: String
}
struct Album: Codable {
    var schemaVersion = 1
    /// The person whose movement is checked (MoveWell); see Person.swift.
    var person: Person?
    var memories: [Memory] = []
    var moments: [Moment] = []
    var deletedFiles: [String]? = []
    /// Standard tests and questionnaires (Checks.swift). Optional so older albums decode.
    var checks: [CheckRecord]? = []
    /// The ability ladder entries (Abilities), newest last.
    var abilities: [AbilityEntry]? = []
}
func clock(_ seconds: Double) -> String {
    let s = max(0, Int(seconds.isFinite ? seconds : 0))
    return String(format: "%d:%02d", s / 60, s % 60)
}
