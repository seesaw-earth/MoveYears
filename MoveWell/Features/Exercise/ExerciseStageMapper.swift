// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// From the sessions' own state to the exercise screen's projection (ExerciseStagePresentation.swift), and the small
// object the screens observe instead of the session itself (UX roadmap 2.4, 3.1).
//
// Why an object of its own: FollowAlongSession publishes its clock every 250 ms while something moves, and the recorded
// session publishes the hand control with every camera frame. Screens that read those directly redraw at that rate.
// The stage model is set by the session at each of its own updates, synchronously (no extra queue, no timer), and
// publishes only when the projection really changes — a transition, a new demonstration, a cue, a choice, a file. The
// countdown, the figure, the camera picture and the dwell ring keep their own small views on the session.
// Nothing here feeds back into the sessions: their clocks, the recorder and the hand control's decisions are untouched.

import Foundation
import Combine

enum ExerciseStage {
    /// Follow Along's screen from its engine at `now` (the session's clock).
    static func follow(_ engine: FollowAlongEngine, exercises: [Exercise], now: TimeInterval, caption: String = "",
                       spokenCues: Bool = false) -> ExerciseStagePresentation {
        func id(_ i: Int?) -> String? { i.flatMap { exercises.indices.contains($0) ? exercises[$0].id : nil } }
        let state = engine.state
        var p = ExerciseStagePresentation(phase: .setup, currentExerciseID: id(engine.index), shownExerciseID: id(engine.shownIndex),
                                          shownIndex: engine.shownIndex, total: exercises.count, instruction: .none,
                                          caption: caption, spokenCues: spokenCues, pace: engine.pace,
                                          revision: engine.stateRevision)
        p.autoAdvance = engine.continuous
        switch state {
        case .idle:
            p.phase = .setup
        case .preparing(let i):
            p.phase = .ready
            p.instruction = .getReady(exercises.indices.contains(i) ? exercises[i].position : nil, recorded: false)
        case .playing(let i):
            p.phase = .moving
            p.demonstration = engine.demonstration(at: now)
            p.demonstrations = engine.items.indices.contains(i) ? engine.items[i].cycles : nil
            p.instruction = .follow(recorded: false)
        case .resting:
            p.phase = .resting
            p.showsRestClock = true
            p.nextExerciseID = p.shownExerciseID
            p.instruction = .rest(recorded: false)
        case .paused(let i, let resting):
            p.phase = .paused
            p.instruction = .paused(resting: resting, recorded: false)
            if resting {
                p.showsRestClock = true
                p.nextExerciseID = p.shownExerciseID
            } else {
                p.demonstration = engine.demonstration(at: now)
                p.demonstrations = engine.items.indices.contains(i) ? engine.items[i].cycles : nil
            }
        case .completed:
            p.phase = .finished
            p.instruction = .finished(recorded: false)
            p.canEnd = false
        case .canceled:
            p.phase = .ended
            p.instruction = .finished(recorded: false)
            p.canEnd = false
        }
        p.actions = FollowAlongButton.buttons(for: state, continuous: engine.continuous).map { b in
            ExerciseActionDescriptor(id: "follow." + b.command.rawValue, title: b.title, symbol: b.symbol,
                                     emphasis: b.primary ? .primary : .secondary,
                                     token: .follow(b.command, shown: state, revision: engine.stateRevision))
        }
        return p
    }

    /// The recorded exercise's screen: Follow Along's (`base`) with the camera's stage, the hand choices and the files.
    static func recorded(base: ExerciseStagePresentation, stage: ExerciseRecordedStage, choices: [ExerciseStageChoice],
                         revision: UInt64, recording: ExerciseRecordingStatus, notice: String? = nil,
                         problem: String? = nil, practice: Int? = nil,
                         setupAdvice: ExerciseSetupAdvice? = nil, upperBody: Bool = false,
                         countdown: Int? = nil) -> ExerciseStagePresentation {
        var p = base
        p.recording = recording
        p.countdown = stage == .arming ? countdown : nil
        p.revision = revision
        p.phonePause = false
        p.notice = notice
        p.problem = problem
        p.closed = stage == .closed
        p.setup = stage == .setup ? setupAdvice : nil
        p.upperBody = upperBody
        // Left before right: the order the TV and the phone show them in.
        p.actions = choices.sorted { $0.zone == .left && $1.zone != .left }.map { c in
            ExerciseActionDescriptor(id: "choice." + c.id, title: c.title, symbol: c.symbol, emphasis: c.primary ? .primary : .secondary,
                                     zone: c.zone, token: .choice(c.id, revision: revision))
        }
        switch stage {
        case .setup:
            p.phase = .setup
            p.instruction = practice.map { .practice(step: $0) } ?? .framing
            p.showsRestClock = false
        case .arming:
            p.phase = .arming
            p.instruction = .arming
            p.showsRestClock = false
        case .recordFailed:
            p.phase = .recordingProblem
            p.instruction = .recordFailed
            p.showsRestClock = false
        case .closing:
            p.phase = .saving
            p.instruction = .saving
            p.showsRestClock = false
            p.canEnd = false
        case .closed:
            p.phase = base.phase == .finished ? .finished : .ended
            p.instruction = .finished(recorded: true)
            p.canEnd = false
            p.actions = []
        case .follow:
            switch base.instruction {
            case .getReady(let position, _): p.instruction = .getReady(position, recorded: true)
            case .follow: p.instruction = .follow(recorded: true)
            case .rest: p.instruction = .rest(recorded: true)
            case .paused(let resting, _): p.instruction = .paused(resting: resting, recorded: true)
            case .finished: p.instruction = .finished(recorded: true)
            default: break
            }
            // While an exercise plays the hand choices are closed: Pause is on the phone (and stepping out of the
            // picture pauses too).
            p.phonePause = base.phase == .moving
        }
        return p
    }

    /// The recording status from the session's files and the camera's confirmed start.
    static func recordingStatus(cameraRunning: Bool, closed: Bool, recordingSince: Double?,
                                segments: [RecordingSegmentRecord.Status]) -> ExerciseRecordingStatus {
        let live: ExerciseRecordingStatus.Live
        if closed { live = .cameraOff }
        else if let since = recordingSince { live = .recording(since: since) }
        else { live = cameraRunning ? .cameraOn : .cameraStarting }
        return ExerciseRecordingStatus(live: live, saving: segments.filter { $0 == .saving }.count,
                                       saved: segments.filter { $0 == .saved }.count, failed: segments.filter { $0 == .failed }.count)
    }
}

/// The exercise screen's projection, published only when it changes.
@MainActor final class ExerciseStageModel: ObservableObject {
    @Published private(set) var presentation: ExerciseStagePresentation

    init(_ initial: ExerciseStagePresentation = ExerciseStagePresentation(phase: .setup, total: 0, instruction: .none)) {
        presentation = initial
    }

    /// Set by the session after each of its updates. Returns true when the projection changed (and was published).
    @discardableResult
    func update(_ next: ExerciseStagePresentation) -> Bool {
        guard next != presentation else { return false }
        presentation = next
        Perf.event("UX phase projected")
        return true
    }
}
