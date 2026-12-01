// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// One screen for an exercise session, whatever shows it (UX roadmap, project 3): the phone in the hand, the phone on a
// stand, the TV. This file is the screen's content as plain values — a projection of the state the sessions already
// own (FollowAlongEngine; RecordedExerciseSession's stage, choices and files), never a second state machine and never a
// second timer. Foundation only; checked on Linux (Checks/linux/ux_main.swift).
//
// - The phase, the exercise on screen and its place in the session; during a rest the figure shows the NEXT exercise
//   (shownExerciseID), which is not one that was done.
// - One instruction, as a meaning (ExerciseInstruction); the screens put it into words (ExerciseStageViews.swift).
// - The actions of the moment as descriptors: a stable ID, the words, a symbol, an emphasis, and the token the press
//   must carry — the state and its revision for Follow Along (FollowAlongSession.command(_:shown:revision:)), the
//   choice and its revision for the recorded exercise (RecordedExerciseSession.choose(_:shownRevision:)). No closure:
//   a press always goes through the session's own checks.
// - The recording's state only as the camera and the files confirmed it: REC from the camera's start, saving, saved
//   (each video registered; its analysis waits for the end of the session), failed.
// The live preview, the hand's marker and the dwell ring are not here: they change with every frame and are drawn by
// their own small views. The rest countdown is drawn by its own view from the session's clock (ExerciseRestClock).

import Foundation

enum ExerciseDisplayPhase: Equatable, Sendable {
    /// Before the first exercise: Follow Along's setup, or the recorded exercise getting into the picture.
    case setup
    /// "Get ready": the figure at its start, waiting for the person.
    case ready
    /// The demonstrations play.
    case moving
    case resting
    case paused
    /// The recorded exercise: the start countdown runs while the camera starts its file; the figure begins when the
    /// countdown is over and the camera has confirmed the recording.
    case arming
    /// The recorded exercise: the camera did not start recording.
    case recordingProblem
    /// The recorded exercise: the last video is being saved.
    case saving
    /// Every exercise played or was skipped to the end.
    case finished
    /// Ended early by the person.
    case ended
}

/// What the screen's one instruction means; the screens put it into words for the distance they are read from.
enum ExerciseInstruction: Equatable, Sendable {
    case none
    /// Recorded: the whole body in the picture, about 2 m away; how to choose with a hand.
    case framing
    /// Recorded, the first time: try choosing with a hand (step 1: one side, step 2: the other).
    case practice(step: Int)
    /// Seated or standing, and how to begin (a tap, or the hand for the recorded exercise).
    case getReady(ExercisePosition?, recorded: Bool)
    case follow(recorded: Bool)
    case rest(recorded: Bool)
    case paused(resting: Bool, recorded: Bool)
    /// Recorded: lower the hand; the figure begins after the countdown (the camera starts recording meanwhile).
    case arming
    case recordFailed
    case saving
    case finished(recorded: Bool)
}

/// A button or a hand choice of the moment.
struct ExerciseActionDescriptor: Equatable, Identifiable, Sendable {
    enum Token: Equatable, Sendable {
        /// Follow Along: the command, for the state and the state revision the screen showed.
        case follow(FollowAlongCommand, shown: FollowAlongState, revision: UInt64)
        /// The recorded exercise: the choice, for the screen revision it was shown with.
        case choice(String, revision: UInt64)
    }
    enum Emphasis: Equatable, Sendable { case primary, secondary }

    /// Stable: "follow.start", "choice.ready", …
    let id: String
    let title: String
    let symbol: String
    let emphasis: Emphasis
    var enabled = true
    /// Where a hand choice sits on the TV (nil: a button only).
    var zone: InteractionZone? = nil
    let token: Token
}

/// The recorded exercise's setup: the one correction shown (it holds still: SetupAdviceHold), or that the camera has
/// no recent frame, or that the whole body is in the picture.
enum ExerciseSetupAdvice: Equatable, Sendable {
    case waiting
    case correction(advice: String, icon: String)
    case good
}

/// What the camera and the files confirmed, for the recorded exercise (nil for Follow Along: nothing is filmed).
struct ExerciseRecordingStatus: Equatable, Sendable {
    enum Live: Equatable, Sendable {
        case cameraStarting
        case cameraOn
        /// The camera confirmed the file started at this host time (the REC clock counts from it).
        case recording(since: Double)
        case cameraOff
    }
    var live: Live
    /// Videos being checked and saved now.
    var saving = 0
    /// Videos saved and registered: each one's 3D analysis waits for the end of the session.
    var saved = 0
    /// Videos that could not be saved (their files are kept on the iPhone).
    var failed = 0
}

struct ExerciseStagePresentation: Equatable, Sendable {
    var phase: ExerciseDisplayPhase
    /// The exercise being done or about to be done (during a rest: the one just played).
    var currentExerciseID: String?
    /// The exercise the figure shows (during a rest: the next one).
    var shownExerciseID: String?
    /// The shown exercise's place, from 0, and how many there are.
    var shownIndex: Int?
    var total: Int
    /// "Demonstration 2 of 3" while one plays or is paused (a teaching loop, never the person's repetitions).
    var demonstration: Int?
    var demonstrations: Int?
    var instruction: ExerciseInstruction
    /// A rest is running down or paused: the countdown is drawn by ExerciseRestClock.
    var showsRestClock = false
    /// A continuous session: when the rest's countdown ends the next exercise starts by itself (the words and the
    /// rest's button say so).
    var autoAdvance = false
    /// Recorded exercise, while starting: the countdown to the figure's first movement ("3", "2", "1").
    var countdown: Int?
    /// During a rest: the next exercise, which the figure shows (labelled "Next").
    var nextExerciseID: String?
    /// The last spoken cue, as text (every cue is also on the screen).
    var caption = ""
    var spokenCues = false
    var pace: FollowAlongPace = .normal
    /// Recorded exercise only.
    var recording: ExerciseRecordingStatus?
    var actions: [ExerciseActionDescriptor] = []
    /// Recorded exercise: Pause on the phone while an exercise plays (the hand choices are closed then).
    var phonePause = false
    /// End is offered (the top bar's ✕): until the session has ended.
    var canEnd = true
    /// The revision the actions were made for (Follow Along's state revision, or the recorded screen's).
    var revision: UInt64 = 0
    /// Recorded exercise: the latest word on the videos (saving, saved, did not start), and a camera problem.
    var notice: String?
    var problem: String?
    /// Recorded exercise: the session has shut the camera down; the summary follows.
    var closed = false
    /// Recorded exercise, while getting into place: the setup's advice (nil: nothing to show now).
    var setup: ExerciseSetupAdvice?
    /// Recorded exercise: only the upper body needs to be in the picture (seated neck and upper-body exercises; a
    /// table is fine). The words for getting into place say so.
    var upperBody = false

    var isFinal: Bool { phase == .finished || phase == .ended }
}

/// A button of the moment, the same on the phone's screen and on the phone as a remote. Each press carries the state
/// it was shown for, and its revision, so a press from an out-of-date screen does nothing.
struct FollowAlongButton: Identifiable, Equatable, Sendable {
    let command: FollowAlongCommand
    let title: String
    let symbol: String
    let primary: Bool

    var id: String { command.rawValue }

    /// `continuous`: the rest's Next starts the next exercise itself, and says so ("Start now").
    static func buttons(for state: FollowAlongState, continuous: Bool = false) -> [FollowAlongButton] {
        let begin = FollowAlongButton(command: .start, title: tr("Begin"), symbol: "play.fill", primary: true)
        let skip = FollowAlongButton(command: .skip, title: tr("Skip"), symbol: "forward.end", primary: false)
        let pause = FollowAlongButton(command: .pause, title: tr("Pause"), symbol: "pause.fill", primary: true)
        let next = continuous
            ? FollowAlongButton(command: .next, title: tr("Start now"), symbol: "play.fill", primary: true)
            : FollowAlongButton(command: .next, title: tr("Next"), symbol: "forward.fill", primary: true)
        let more = FollowAlongButton(command: .extendRest, title: tr("+30 s rest"), symbol: "plus", primary: false)
        let resume = FollowAlongButton(command: .resume, title: tr("Resume"), symbol: "play.fill", primary: true)
        switch state {
        case .preparing:
            return [begin, skip]
        case .playing:
            return [pause, skip]
        case .resting:
            return [next, more, FollowAlongButton(command: .pause, title: pause.title, symbol: pause.symbol, primary: false)]
        case .paused(_, let resting):
            return [resume, resting ? FollowAlongButton(command: .next, title: next.title, symbol: next.symbol, primary: false) : skip]
        default:
            return []
        }
    }
}

/// The recorded exercise's own stage, as the projection needs it (RecordedExerciseSession.Stage, and closed).
enum ExerciseRecordedStage: Equatable, Sendable {
    case setup, follow, arming, recordFailed, closing, closed
}

/// A hand choice as the recorded session offers it.
struct ExerciseStageChoice: Equatable, Sendable {
    let zone: InteractionZone
    let id: String
    let title: String
    let symbol: String
    let primary: Bool
}
