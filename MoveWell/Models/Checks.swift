// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// MoveWell's records: one CheckRecord per test or questionnaire, with the value measured the standard way
// (`timed`: a helper's timer, a count, confirmed holds), the conditions a clinician needs to read it, the video's
// experimental estimates (`video`) and the answers of a questionnaire. Ability ladder entries live alongside.
// Stored in album.json; every field added later must be optional. Foundation only.

import Foundation

enum CheckKind: String, Codable, CaseIterable, Identifiable, Sendable {
    // Performance tests (recorded on video)
    case tug, chair5, chair30, balance, walk4m, tremor
    // Senior Fitness Test items (Rikli & Jones), recorded on video
    case armCurl, step2min, sitReach, backScratch
    // Recorded for the clinician, not scored: the TUG while naming animals, a turn on the spot each way
    case tugDual, turn180
    // Neurological movement tests (an opt-in module; recorded for the clinician, never scored): arm drift and
    // finger-to-nose, finger tapping / opening and closing the hand / turning it, toe tapping and leg lifts,
    // heel-to-toe walking, walking on the toes and on the heels (on video); tapping two targets and tracing a spiral
    // (on the touchscreen, no camera)
    case armDrift, handMoves, footMoves, tandemWalk, heelToeWalk, screenTap, spiral
    // Questionnaires
    case falls, frail, sarcF
    // Entered by hand (measured elsewhere)
    case grip, calf
    var id: String { rawValue }

    var isTest: Bool {
        [.tug, .chair5, .chair30, .balance, .walk4m, .tremor, .armCurl, .step2min, .sitReach, .backScratch, .tugDual, .turn180].contains(self)
            || isNeuro
    }
    var isQuestionnaire: Bool { [.falls, .frail, .sarcF].contains(self) }
    /// The neurological movement tests: shown only when the module is on in the profile.
    var isNeuro: Bool { [.armDrift, .handMoves, .footMoves, .tandemWalk, .heelToeWalk, .screenTap, .spiral].contains(self) }
    /// Done on the touchscreen: no camera, no video.
    var isTouch: Bool { [.screenTap, .spiral].contains(self) }
    /// Done sitting down (the neurological tests of the arms, hands and feet, and the touchscreen tests).
    var isSeated: Bool { [.tremor, .armDrift, .handMoves, .footMoves, .screenTap, .spiral].contains(self) }
    /// A video of it can be chosen from Photos: not the tests whose parts the app times while recording (without
    /// those times the video cannot be split into its parts), and not the touchscreen tests.
    var importable: Bool { isTest && !isTouch && ![.armDrift, .handMoves, .footMoves, .heelToeWalk].contains(self) }
    /// Filmed in landscape: a portrait picture cannot hold the whole walking path.
    var filmedInLandscape: Bool { [.tug, .tugDual, .walk4m].contains(self) }
    /// Not to be done alone: the dual task, the turn and the neurological walking tests ask for someone standing by.
    var needsHelper: Bool { [.tugDual, .turn180, .tandemWalk, .heelToeWalk].contains(self) }

    /// The standards.json measure key of the primary value.
    var measure: String? {
        switch self {
        case .tug: return "tug_s"
        case .chair5: return "chair5_s"
        case .chair30: return "chair30_count"
        case .walk4m: return "gait_speed_mps"
        case .balance: return "balance_points"
        case .frail: return "frail_points"
        case .sarcF: return "sarcf_points"
        case .grip: return "grip_kg"
        case .calf: return "calf_cm"
        case .armCurl: return "arm_curl_count"
        case .step2min: return "step2min_count"
        case .sitReach: return "sit_reach_cm"
        case .backScratch: return "back_scratch_cm"
        case .tugDual: return "tug_dual_s"
        case .tremor, .falls, .turn180, .armDrift, .handMoves, .footMoves, .tandemWalk, .heelToeWalk, .screenTap, .spiral: return nil
        }
    }
}

/// Who ran the test: it is part of the record a clinician reads.
enum Tester: String, Codable, CaseIterable, Identifiable, Sendable {
    case selfAlone = "self", family, professional
    var id: String { rawValue }
}

/// How a test was done (protocol details that change the number).
struct TestConditions: Codable, Hashable, Sendable {
    var tester: Tester = .family
    var walkingAid: WalkingAid = .none
    /// Chair with armrests (TUG uses one; chair-stand tests use a chair without).
    var chairHasArms: Bool?
    var chairHeightCm: Double?
    /// The arms were needed to stand up (chair-stand tests then score 0 / use the modified test).
    var usedArms: Bool?
    /// Usual footwear (STEADI) or barefoot.
    var footwear: String?
    /// Trial number within the session (1 = first; practice trials are not saved).
    var trial: Int = 1
    /// Seconds into the video when "Go" was said (from the app's own cue).
    var cueOffset: Double?
    /// Turn on the spot: seconds into the video of each turn's cue (the first is cueOffset).
    var cueOffsets: [Double]?
    /// Dual-task TUG: the ordinary TUG done the same day (seconds on the helper's timer), for the dual-task cost.
    var singleTaskSeconds: Double?
    /// Balance: the stance windows the app timed (seconds into the video).
    var windows: [BalanceWindow]?
    /// "left" | "right": the arm with the weight (arm curl), the extended leg (sit-and-reach) or the hand over the
    /// shoulder (back scratch).
    var side: String?
    /// Arm curl: the dumbbell's weight (Senior Fitness Test: 2.3 kg for women, 3.6 kg for men).
    var weightKg: Double?
    /// Chair-stand tests: the person's body weight on the day (kg), for sit-to-stand muscle power.
    var bodyMassKg: Double?
    /// Neurological tests: the parts the app timed while recording (seconds into the video).
    var segments: [TaskWindow]?
    /// What the app said during the recording and when (the instruction of each part, its start cue, its end):
    /// the labels of the video's time. Nil in records made before these were kept.
    var cues: [CheckCue]?
    /// Heel-to-toe walk: the arms were crossed over the chest (the standard tests cross them).
    var armsCrossed: Bool?
    /// Touchscreen tests: the hand the person writes with ("left" / "right"), and the screen (points) and phone.
    var writingHand: String?
    var screen: String?
    /// Done in the unattended mode: alone, the phone on a stand, a TV as the screen (UnattendedSession).
    var unattended: Bool?
    /// Unattended timed tests: where the app put the start (Go) and the end in the video, for a person to check frame
    /// by frame (TimingReviewView). Until then the test has no standard value.
    var proposed: VideoTimingProposal?
    /// Toe and heel standing in place (the unattended mode's version of toe and heel walking, holding the counter).
    var inPlace: Bool?
    var protocolVersion = "movewell-1"
    /// The sitting this trial belongs to: one guided check, one test with its "Do it again" trials, or one unattended
    /// session. Formal choices (the better of two walks, an SPPB from one battery) use only trials of one session.
    /// nil in records made before sessions existed: those are grouped by day, as a retrospective summary.
    var sessionID: UUID?
    /// Dual-task TUG: the ordinary TUG record whose time `singleTaskSeconds` is (the identified prerequisite).
    var singleTaskRecordID: UUID?
}

/// The unattended mode's start and end of a timed test in its video (seconds into the video).
struct VideoTimingProposal: Codable, Hashable, Sendable {
    /// Go: when the start beep was heard in the room ("heard"), or when it was played plus the audio delay iOS
    /// reports ("estimated").
    var start: Double?
    var startSource: String?
    /// The live estimate of the end (the fifth full stand; the heel past the 4 m line; seated again).
    var end: Double?
    /// The live view saw the wrists at or below the hips while standing up (chair stands: the arms may have helped).
    var armsSeen: Bool?
}

/// A person's frame-by-frame check of an unattended timed test: from then on its standard value.
struct VideoTimingReview: Codable, Hashable, Sendable {
    var start: Double
    var end: Double
    var reviewer: Tester
    var date: Date
    /// Chair stands: the arms were used (the result then scores as unable, as with a helper).
    var usedArms: Bool?
    var seconds: Double { end - start }
}

/// One balance position: how long it was held (up to 10 s).
struct StanceHold: Codable, Hashable, Sendable {
    /// side_by_side | semi_tandem | tandem | single_leg_right | single_leg_left (named by the standing leg;
    /// single_leg in older records)
    var stance: String
    var seconds: Double
    /// Held the full 10 s.
    var completed: Bool
}

/// One turn on the spot, counted and timed by the helper.
struct TurnTrial: Codable, Hashable, Sendable {
    /// "right" (clockwise seen from above) or "left".
    var direction: String
    /// Every step of the half turn, the one bringing the feet together included.
    var steps: Int?
    /// From the cue until the person stood still facing the other way (the helper's tap).
    var seconds: Double?
}

/// The value measured the standard way. Only these values are scored in the public build.
struct TimedResult: Codable, Hashable, Sendable {
    /// TUG, five chair stands, 4 m walk: seconds on the helper's timer.
    var seconds: Double?
    /// 30 s chair stands: full stands; 30 s arm curl: full curls; 2 min step: right-knee lifts to the target.
    var count: Int?
    /// Sit-and-reach, back scratch: each trial measured with the ruler (cm, + past the toe or fingers overlapping,
    /// − short of the toe or apart); `value` is the better one.
    var trials: [Double]?
    /// Turn on the spot: each way.
    var turns: [TurnTrial]?
    /// Dual-task TUG: different animals named, when the helper counted them (the video has no sound).
    var animals: Int?
    /// Calf: the finger-ring (Yubi-wakka) self-test instead of, or as well as, the tape: bigger | fits | smaller.
    var fingerRing: String?
    /// Standing balance: each position tried.
    var stances: [StanceHold]?
    /// Could not do the test (or needed the arms for a chair-stand test).
    var unable: Bool?
    /// Entered measurements (grip kg, calf cm); the better sit-and-reach or back scratch trial (cm).
    var value: Double?
    /// Heel-to-toe walk: correct heel-to-toe steps out of 10 (Cohen 2018; FGA item 7).
    var tandemSteps: Int?
    /// Walking on the toes / on the heels: steps (up to 10) before a heel, or the front of a foot, came down.
    var toeSteps: Int?
    var heelSteps: Int?
    /// … and which foot came down first: "left", "right" or "both" (nil: neither).
    var toeDropped: String?
    var heelDropped: String?
    /// Held a counter, a wall or the helper during the walk.
    var heldOn: Bool?
    /// Unattended timed tests: the frame-by-frame check that gave `seconds`.
    var review: VideoTimingReview?

    /// 4 m walk speed (m/s).
    var gaitSpeed: Double? { seconds.flatMap { $0 > 0 ? 4.0 / $0 : nil } }
}

extension CheckRecord {
    /// Dual-task TUG: (dual − single) / single × 100 (Åhman 2020's TUGdt cost); positive when slower.
    var dualTaskCostPercent: Double? {
        guard kind == .tugDual, let dual = timed?.seconds, let single = conditions?.singleTaskSeconds, single > 0 else { return nil }
        return (dual - single) / single * 100
    }
    /// Dual-task TUG: animals named per 10 seconds of the test.
    var animalsPer10s: Double? {
        guard kind == .tugDual, let n = timed?.animals, let t = timed?.seconds, t > 0 else { return nil }
        return Double(n) / t * 10
    }
}

/// STEADI's TUG observation checklist, ticked by the helper or clinician.
enum GaitObservation: String, Codable, CaseIterable, Identifiable, Sendable {
    case slowTentative, lossOfBalance, shortStrides, littleArmSwing, steadyingOnWalls, shuffling, enBlocTurning, aidMisuse
    var id: String { rawValue }
}

/// The video's experimental estimates (Assessment/Measures.swift).
struct VideoEstimates: Codable, Hashable, Sendable {
    var engine: String
    var generatedAt: Date = Date()
    var chair: ChairStandEstimate?
    var tug: TUGEstimate?
    var walk: WalkEstimate?
    var balance: [BalanceEstimate]?
    var tremor: TremorEstimate?
    var armCurl: ArmCurlEstimate?
    var step: StepTestEstimate?
    var sitReach: SitReachEstimate?
    var backScratch: BackScratchEstimate?
    var turn: TurnInPlaceEstimate?
    // Neurological movement tests (Assessment/NeuroMeasures.swift): recorded for the clinician, never scored.
    var armExam: ArmExamEstimate?
    /// Beyond the reference's arm examination: the elbow's range in finger-to-nose, the rhythm, what was seen
    /// (NeuroTracks; nil in estimates made before it existed).
    var neuro: NeuroExtras?
    var hands: MovementTasksEstimate?
    var feet: MovementTasksEstimate?
    var tandem: TandemEstimate?
    var heelToe: HeelToeEstimate?

    /// The estimate comparable to the timed value, if any.
    var primary: Double? {
        if let t = tug?.time_s { return t }
        if let c = chair { return c.measure == "chair_thirty" ? c.count.map(Double.init) : c.time_s }
        if let w = walk?.time_s { return w }
        if let c = armCurl?.count { return Double(c) }
        if let c = step?.count { return Double(c) }
        if let r = sitReach?.reach_cm { return r }
        if let r = backScratch?.score_cm { return r }
        return nil
    }
}

struct FrailAnswers: Codable, Hashable, Sendable {
    var fatigue: Bool?
    var resistance: Bool?
    var ambulation: Bool?
    var illnesses: Int?
    var weightLoss: Bool?
    var complete: Bool { fatigue != nil && resistance != nil && ambulation != nil && illnesses != nil && weightLoss != nil }
}

struct SarcFAnswers: Codable, Hashable, Sendable {
    var strength: Int?
    var walking: Int?
    var chair: Int?
    var stairs: Int?
    var falls: Int?
    var complete: Bool { [strength, walking, chair, stairs, falls].allSatisfy { $0 != nil } }
}

struct QuestionnaireAnswers: Codable, Hashable, Sendable {
    var falls: FallAnswers?
    var frail: FrailAnswers?
    var sarcF: SarcFAnswers?
}

/// The touchscreen tests' results for each hand ("left" / "right"), measured by the phone itself. The touches and the
/// trace are kept beside album.json (TouchTraceStore) for the drawing in the result and the report.
struct TouchResults: Codable, Hashable, Sendable {
    var taps: [String: TapResult]?
    var spirals: [String: SpiralResult]?
    /// The raw touches could not be saved and the person kept the result without them (TouchEvidence): no drawing,
    /// nothing to check the numbers against.
    var traceMissing: Bool?
}

struct CheckRecord: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var date: Date
    var kind: CheckKind
    var memoryID: UUID?
    var conditions: TestConditions?
    var timed: TimedResult?
    var video: VideoEstimates?
    var touch: TouchResults?
    var answers: QuestionnaireAnswers?
    var observations: [GaitObservation]?
    var note: String = ""
    /// Stopped by the safety questions or the Stop button.
    var stopped: Bool?
    /// Ended by an interruption, not by the protocol or a tester's judgement: the app left the screen during the test,
    /// or the unattended session was stopped while it ran. Such a trial has no value and is not an inability either
    /// (CheckSummary.eligible); nil in older records.
    var interrupted: Bool?
}

// MARK: - ability ladder

/// The ability ladder: from the hardest (first to become difficult, Wloch 2016 / Bendayan 2017) to the most
/// basic (Katz 1963). Items 4 and 5 are WS/T 888's motor screening question and InCHIANTI's mobility definition.
enum AbilityItem: String, Codable, CaseIterable, Identifiable, Sendable {
    case severalFlights, stoopKneel, upFromFloor, walk400m, tenSteps, carry4kg, chairNoArms, oneLeg10s,
         walkRoomNoAid, bedTransfer, dressing, bathing
    var id: String { rawValue }
}

enum AbilityLevel: Int, Codable, CaseIterable, Identifiable, Sendable {
    case easily = 3, someDifficulty = 2, withHelp = 1, notAble = 0
    var id: Int { rawValue }
}

struct AbilityEntry: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var date: Date
    var item: AbilityItem
    var level: AbilityLevel
    var memoryID: UUID?
    var note: String = ""
}
