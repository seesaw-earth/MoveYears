// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Recorded self-service exercise (Pose Control and 3D Exercise plan §1, §4, §6, §8): the person chose to be filmed
// while following the figure; the TV is the screen, a hand is the remote, the iPhone on its stand films and records.
// EXPERIMENTAL: offered only when Settings › Recorded exercise is on, and chosen each time in Follow Along's setup.
//
// Who owns what (nothing is duplicated):
// - FollowAlongSession: the exercise's one clock, voice and transitions (unchanged; ordinary Follow Along is the
//   same session without this).
// - One CameraController: the movie file and the frames for the live pose, on one capture session. The live pose
//   (LivePipeline, YOLO26n) drives the setup check, the hand control and the "still in view" check; it never
//   measures. Movie files are silent (no microphone here).
// - PoseInteraction + InteractionGate: choices by hand, only in navigation windows (setup, Get ready, rest, pause,
//   the end); closed while an exercise plays, so a raised arm in a shoulder exercise never skips anything.
// - ExerciseRecorder: one file per exercise block; the figure begins only in a file the camera has confirmed; a pause
//   ends the file as a part; a long block is split; every file validated, then registered once under its own ID
//   with its analysis pinned to InstantHMR (LocalStore.registerRecording). The analysis queue is paused for the
//   whole session (setCaptureActive) and runs afterwards.
// - ExerciseSessionRecord: the routine as it was, the attempts, the files, when the exercise ran in each file — with
//   how its demonstrations were timed, so every second of a video can be labelled: lead-in, demonstration 1, 2, 3 …,
//   tail — and the session's events (bounded), beside the album.
//
// From "I'm ready" to the first movement (2026-11-27, after the first device trial: the wait felt like a stall). Before,
// three things were waited for one after the other, with nothing on the screen but "lower your hands": the hands seen
// lowered (5 s when a lowered hand had left the picture, as it does at a table), then the camera's new file, then a
// second of lead-in. Now they run together, behind a countdown the person can see: the choice starts the file at once
// and a "3 · 2 · 1" on the screen; the hand comes down meanwhile; the figure begins when the count is over and the
// camera has confirmed the file (the count holds on 1 if the camera is late). With only the upper body in the picture,
// a hand out of sight counts as lowered (InteractionProfile.unseenLowered).
//
// A continuous session (several exercises in a row; FollowAlongEngine.continuous): "I'm in place" is the person's
// start — the first exercise begins after a longer count, with no second choice to hold — and after each exercise the
// rest's own countdown leads into the next. The next file is started shortly before the rest ends (`preRoll`); the
// rest waits if the camera is late. If the movement then does not come (pause, more rest, the end), that file holds
// no exercise and is discarded. Nobody in the picture for 5 s during such a rest pauses the session, as during an
// exercise: the routine never runs on in an empty room.
//
// Stopping. During an exercise the hand does not navigate. To stop: step out of the picture (5 s: the session
// pauses), press Pause on the phone, or simply stop moving — each block is short and ends in a choice. The TV says
// so. If the camera stops sending frames at all, the session pauses after 3 s and says why (FreshSampleWatchdog); it
// never resumes by itself. A gesture is not an emergency mechanism, and neither is the watchdog (no claim is made that
// they are).
//
// Practice (UX roadmap 3.4): the first time, the setup offers to try one choice and lower the hand, then the other side
// — the same PoseInteraction and gate, with choices that navigate nothing — or to skip it. The hand and the hold time
// are the person's own choice in Settings (HandControlPreferences), within the profile's bounds; the session record
// keeps the profile used.
//
// None of this has run on a device (VALIDATION.md §2): the thresholds are first choices; real users decide them.

import Foundation
import Combine
import AVFoundation
import UIKit

/// One choice on the TV (left or right) and on the phone.
struct RecordedChoice: Equatable, Identifiable {
    let id: String
    let title: String
    let symbol: String
    let primary: Bool
}

@MainActor
final class RecordedExerciseSession: ObservableObject, Identifiable {
    enum Stage: Equatable {
        /// The camera starts; the person gets into the picture.
        case setup
        /// Following the session's state (Get ready, the exercise, rest, pause, the end).
        case follow
        /// Ready (or Resume) chosen: the start countdown runs while the camera starts its file, then the movement.
        case arming(FollowAlongCommand)
        /// The camera did not start recording: try again, or carry on without recording this block.
        case recordFailed(FollowAlongCommand)
        /// The last video is being saved before the camera stops.
        case closing
    }

    let id = UUID()
    let follow: FollowAlongSession
    let camera = CameraController()
    let live = LivePipeline()
    let setup = SetupMonitor()

    @Published private(set) var stage: Stage = .setup { didSet { project() } }
    /// Changes with every camera frame: only the hand's marker and the dwell ring read it (ZoneChoicesView).
    @Published private(set) var interaction = PoseInteraction()
    @Published private(set) var choices: [InteractionZone: RecordedChoice] = [:] { didSet { project() } }
    @Published private(set) var revision: UInt64 = 0
    /// Host time the current file started (the REC timer); nil when not recording.
    @Published private(set) var recordingSince: Double? { didSet { project() } }
    /// "Saving the video…", "Video saved" (with when it is analysed: AnalysisWords.segmentSaved), or a problem.
    @Published private(set) var notice: String? { didSet { project() } }
    /// Changes with every analysed frame: only the setup picture's skeleton reads it.
    @Published private(set) var pose: LivePose?
    /// Width / height of the upright picture (for drawing the skeleton over the camera's picture).
    @Published private(set) var aspect = 9.0 / 16
    @Published private(set) var problem: String? { didSet { project() } }
    /// The start countdown on show while arming ("3", "2", "1"); nil otherwise.
    @Published private(set) var countdown: Int? { didSet { project() } }
    @Published private(set) var saved = 0
    @Published private(set) var closed = false { didSet { project() } }
    @Published private(set) var record: ExerciseSessionRecord { didSet { project() } }
    /// What the screens show (ExerciseStageMapper.swift): Follow Along's projection with the camera's stage, the
    /// choices and the files, published only when it changes. The screens observe this, not the session, which
    /// publishes the hand control and the picture with every frame.
    let screen = ExerciseStageModel()
    private var base: ExerciseStagePresentation
    private var cameraRunning = false
    private var screenLink: AnyCancellable?
    /// The hand practice under way in the setup (nil: none, or done).
    @Published private(set) var practice: PracticeStep? { didSet { project() } }
    enum PracticeStep: Equatable { case first, second }
    /// No frame at all from the camera for a while (FreshSampleWatchdog).
    private var watchdog: FreshSampleWatchdog?
    /// The setup's one correction, held still (SetupAdviceHold), and what was last said of it.
    @Published private(set) var setupAdvice: ExerciseSetupAdvice? { didSet { project() } }
    private var adviceHold = SetupAdviceHold()
    /// When a correction is said: a new one 4 s after the last speech, the same one after 12 s and three times in all,
    /// a minor one once (SetupAdviceSpeech).
    private var adviceSpeech = SetupAdviceSpeech(gap: 4, repeatAfter: 12, maxTimes: 3)
    private var spokeGood = false
    /// What the camera needs to see for this session's exercises: only the upper body when every one is a seated neck
    /// or upper-body exercise (a table is fine, the phone may lean), else the whole body.
    let framing: ExerciseFraming
    /// The latest frame's acquisition time (the setup screen says "waiting for the camera" without a recent one).
    private(set) var lastFrameHost: Double?
    /// Seconds without any frame before a moving exercise pauses.
    static let frameGap = 3.0

    private weak var store: LocalStore?
    private var recorder = ExerciseRecorder()
    /// A file the recorder asked for while the camera was not yet free (beginFile).
    private var pendingFile: UUID?
    private var gate = InteractionGate()
    private var generation: UInt64 = 0
    private var cancellables = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []
    private var shownState: FollowAlongState
    private var armedAt: Double?
    private var armingShown: FollowAlongState?
    /// The countdown under way: how many counts, and how long each lasts.
    private var armCounts = RecordedExerciseSession.counts
    private var armStep = RecordedExerciseSession.countStep
    /// The file started for the countdown under way (never an earlier file still writing its tail).
    private var armedSegment: UUID?
    /// A continuous session: the file started near the end of a rest, for the exercise about to begin; and since when
    /// the rest has been held for a camera that would not start one.
    private var preRolled: UUID?
    private var preRollHeldSince: Double?
    private var unrecordedBlock = false
    private var playingSegment: UUID?
    private var unseenSince: Double?
    private var lockedSubject: Int?
    private var nextStopReason: SegmentEnd?
    private var attemptOfExercise: [Int: Int] = [:]
    private var ticker: Task<Void, Never>?
    /// The file the camera is writing now (from its own callbacks).
    private var cameraFile: UUID?

    /// The start countdown after "I'm ready" or "Resume": three counts, on the screen and said, while the hand comes
    /// down and the camera starts its file (about two seconds in all; nothing is waited for unseen).
    static let counts = 3
    static let countStep = 0.7
    /// A continuous session's first exercise, straight after "I'm in place": five slower counts, time to read the
    /// exercise's name and take its start position.
    static let firstCounts = 5
    static let firstCountStep = 1.0
    /// The camera must have confirmed the file at least this long before the figure begins, and the file runs this
    /// long after the last demonstration.
    static let leadIn = 0.3
    static let tail = 1.0
    /// A continuous session: the next exercise's file is started this long before its rest ends, and "Start now" by
    /// hand runs the rest down from this many seconds.
    static let preRoll = 2.5
    static let startNowLead = 3.0
    /// Out of view this long while an exercise plays, or during a continuous session's rest: the session pauses (an
    /// independent way to stop; and a routine never runs on in an empty room).
    static let outOfViewPause = 5.0
    /// The camera not ready to start a file this long after the countdown: say so rather than wait without end.
    static let cameraWait = 10.0
    /// Only the upper body in the picture: a hand out of sight this long counts as lowered.
    static let unseenLowered = 0.5
    /// A file's longest length (then the next file follows), and the space a block needs (HEVC 720p30, generous).
    static let maxFileSeconds = 600.0
    static let bytesPerSecond: Int64 = 1_000_000

    init(follow: FollowAlongSession, plan: FollowAlongPlan, store: LocalStore) {
        self.follow = follow
        self.store = store
        shownState = follow.state
        record = ExerciseSessionRecord(id: UUID(), startedAt: Date(), title: plan.title,
                                       items: plan.items.map { .init(exerciseID: $0.exerciseID, cycles: $0.cycles, cycleSeconds: $0.cycleSeconds,
                                                                     restSeconds: $0.restSeconds) },
                                       pace: plan.pace.rawValue)
        base = follow.screen.presentation
        framing = ExerciseFraming.of(follow.exercises)
        interaction = PoseInteraction(profile: HandControlPreferences.profile())
        if framing == .upperBody {
            // At a table a lowered hand leaves the picture: it must not be waited for.
            var seated = interaction.profile
            seated.unseenLowered = Self.unseenLowered
            interaction.setProfile(seated)
        }
        let p = interaction.profile
        record.interaction = InteractionProfileSnapshot(hand: p.hand.rawValue, dwell: p.dwellSeconds, raise: p.raise, mirrored: p.mirrored)
        record.continuous = follow.engine.continuous
        record.plan = plan.planSession.map { PlanOrigin(planID: $0.planID, session: $0.session, planName: plan.planName ?? plan.title) }
        // Follow Along's projection is published on the main actor, synchronously, with its new value.
        screenLink = follow.screen.$presentation.sink { [weak self] next in
            MainActor.assumeIsolated {
                self?.base = next
                self?.project()
            }
        }
        project()
    }

    // MARK: start and end

    func start() {
        guard generation == 0 else { return }
        store?.setCaptureActive(true)                     // no analysis while the session keeps the camera
        UIApplication.shared.isIdleTimerDisabled = true
        camera.live = live
        camera.listensForBeep = false                     // the movie files stay silent; no microphone here
        camera.landscape = false
        camera.frameRate = 30
        // With no TV the front camera films, so the phone's screen — the picture, the words, the choices — faces the
        // person. Chosen once; the camera does not change sides during the session.
        camera.facing = CameraLensChooser.facing(selfFilming: true, tvConnected: TVDisplay.shared.connected)
        camera.maxRecordingSeconds = Self.maxFileSeconds
        camera.extraFreeBytes = Int64(Self.maxFileSeconds) * Self.bytesPerSecond
        camera.onFile = { [weak self] event in self?.fileEvent(event) }
        live.wantsPicture = false      // the setup picture is the camera's own feed (LiveCameraView)
        live.onResult = { [weak self] r in self?.handle(r) }
        camera.$running.sink { [weak self] running in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.cameraRunning = running
                self.project()
            }
            guard running else { return }
            self.recorder.cameraReady()
        }.store(in: &cancellables)
        camera.$denied.sink { [weak self] denied in
            if denied { self?.problem = tr("MoveYears may not use the camera. Allow it in Settings › MoveYears, or follow without being filmed.") }
        }.store(in: &cancellables)
        camera.$error.sink { [weak self] e in if let e { self?.problem = e } }.store(in: &cancellables)
        follow.$engine.sink { [weak self] engine in
            Task { @MainActor in self?.followChanged(engine.state) }
        }.store(in: &cancellables)
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.nextStopReason = .interrupted }
        })
        generation = 1
        try? ExerciseSessionStore.save(record)
        log("session started")
        // The camera and the live pose get a few seconds to start before a missing frame counts.
        watchdog = FreshSampleWatchdog(grace: Self.frameGap, start: LivePipeline.hostNow + 5)
        if !HandControlPreferences.practiceDone() { practice = .first }
        camera.start()
        ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                self?.tick()
            }
        }
        present()
    }

    /// Finish: end the exercise, save what is being recorded, then stop the camera and let the analysis run.
    func close() {
        guard stage != .closing, !closed else { return }
        if !follow.state.isFinal { follow.command(.end, shown: follow.state) }
        nextStopReason = .ended
        apply(recorder.stop(.ended))
        stage = .closing
        present()
        log("closing")
        Task { @MainActor [weak self] in
            // The camera keeps running until its last file is finished and saved (at most 15 s).
            for _ in 0..<75 {
                guard let self, self.recorder.busy else { break }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            self?.shutDown()
        }
    }

    /// The screen went away without Close (the cover dismissed): stop everything.
    func tearDown() {
        guard !closed else { return }
        if !follow.state.isFinal { follow.command(.end, shown: follow.state) }
        apply(recorder.stop(.ended))
        shutDown()
    }

    private func shutDown() {
        guard !closed else { return }
        ticker?.cancel()
        ticker = nil
        apply(recorder.cameraStopped())
        camera.stopSession()
        live.onResult = nil
        camera.onFile = nil
        cancellables.removeAll()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        record.endedAt = Date()
        record.status = follow.state == .completed ? .finished : .interrupted
        log("session ended")
        UIApplication.shared.isIdleTimerDisabled = false
        store?.setCaptureActive(false)                    // the pinned 3D analyses may run now
        closed = true
    }

    // MARK: the screens' projection

    /// From the session's own state just set; published only if it changed. No queue, no timer.
    private func project() {
        let kind: ExerciseRecordedStage
        if closed {
            kind = .closed
        } else {
            switch stage {
            case .setup: kind = .setup
            case .follow: kind = .follow
            case .arming: kind = .arming
            case .recordFailed: kind = .recordFailed
            case .closing: kind = .closing
            }
        }
        let list = choices.map { ExerciseStageChoice(zone: $0.key, id: $0.value.id, title: $0.value.title, symbol: $0.value.symbol,
                                                    primary: $0.value.primary) }
        let files = record.attempts.flatMap { $0.segments.map(\.status) }
        let status = ExerciseStage.recordingStatus(cameraRunning: cameraRunning, closed: closed, recordingSince: recordingSince,
                                                   segments: files)
        let step: Int? = stage == .setup ? practice.map { $0 == .first ? 1 : 2 } : nil
        screen.update(ExerciseStage.recorded(base: base, stage: kind, choices: list, revision: revision, recording: status,
                                             notice: notice, problem: problem, practice: step, setupAdvice: setupAdvice,
                                             upperBody: framing == .upperBody, countdown: countdown))
    }

    // MARK: choices

    /// The choices of the moment, by stage and by the session's state.
    private func currentChoices() -> [InteractionZone: RecordedChoice] {
        switch stage {
        case .setup:
            // The practice first (the first time): choices that navigate nothing.
            switch practice {
            case .first:
                return [.left: RecordedChoice(id: "practice.skip", title: tr("Skip the practice"), symbol: "forward.end", primary: false),
                        .right: RecordedChoice(id: "practice.right", title: tr("Try it here"), symbol: "hand.raised", primary: true)]
            case .second:
                return [.left: RecordedChoice(id: "practice.left", title: tr("Now this side"), symbol: "hand.raised", primary: true),
                        .right: RecordedChoice(id: "practice.skip", title: tr("Skip the practice"), symbol: "forward.end", primary: false)]
            case nil:
                return [.left: RecordedChoice(id: "end", title: tr("End"), symbol: "xmark", primary: false),
                        .right: RecordedChoice(id: "inplace", title: tr("I'm in place"), symbol: "checkmark", primary: true)]
            }
        case .arming, .closing:
            return [:]
        case .recordFailed:
            return [.left: RecordedChoice(id: "norecord", title: tr("Go on without filming"), symbol: "video.slash", primary: false),
                    .right: RecordedChoice(id: "retry", title: tr("Try again"), symbol: "arrow.counterclockwise", primary: true)]
        case .follow:
            switch follow.state {
            case .preparing:
                return [.left: RecordedChoice(id: "skip", title: tr("Skip"), symbol: "forward.end", primary: false),
                        .right: RecordedChoice(id: "ready", title: tr("I'm ready"), symbol: "play.fill", primary: true)]
            case .resting:
                // A continuous session: the rest's countdown ends in the next exercise; "Start now" shortens it.
                let next = follow.engine.continuous
                    ? RecordedChoice(id: "next", title: tr("Start now"), symbol: "play.fill", primary: true)
                    : RecordedChoice(id: "next", title: tr("Next"), symbol: "forward.fill", primary: true)
                return [.left: RecordedChoice(id: "more", title: tr("+30 s rest"), symbol: "plus", primary: false),
                        .right: next]
            case .paused:
                return [.left: RecordedChoice(id: "end", title: tr("End"), symbol: "xmark", primary: false),
                        .right: RecordedChoice(id: "resume", title: tr("Resume"), symbol: "play.fill", primary: true)]
            case .completed, .canceled:
                return [.right: RecordedChoice(id: "finish", title: tr("Finish"), symbol: "checkmark", primary: true)]
            case .idle, .playing:
                return [:]
            }
        }
    }

    /// A new screen: new choices, a new revision; the window opens when there is something to choose.
    private func present() {
        let next = currentChoices()
        revision &+= 1
        choices = next
        shownState = follow.state
        let open = !next.isEmpty
        interaction.setWindow(open: open)
        interaction.present(next.mapValues(\.id), revision: revision)
        gate.present(allowed: Set(next.values.map(\.id)), revision: revision, epoch: interaction.epoch, open: open)
    }

    /// A choice by touch on the phone (its button carries the revision it was shown with).
    func choose(_ id: String, shownRevision: UInt64) {
        guard shownRevision == revision, choices.values.contains(where: { $0.id == id }) else {
            log("touch refused: \(id) (an earlier screen)")
            return
        }
        log("touch: \(id)")
        perform(id)
    }

    /// Pause from the phone, whatever its screen showed (never in the way of stopping).
    func pauseFromPhone() {
        log("touch: pause")
        follow.command(.pause, shown: follow.state)
    }

    private func perform(_ id: String) {
        let shown = shownState
        switch id {
        case "practice.right":
            guard practice == .first else { return }
            practice = .second
            notice = tr("Well done. Lower your hand, then try the other side.")
            follow.announce(notice ?? "")
            present()
        case "practice.left", "practice.skip":
            guard practice != nil else { return }
            if id == "practice.left" {
                notice = tr("Well done: that is how you choose. Lower your hand.")
                follow.announce(notice ?? "")
            }
            practice = nil
            HandControlPreferences.setPracticeDone(true)
            log(id == "practice.left" ? "practice done" : "practice skipped")
            present()
        case "inplace":
            notice = nil
            stage = .follow
            // A continuous session: being in place is being ready. The first exercise begins after a longer count —
            // its name on the screen — with no second choice to hold.
            if follow.engine.continuous, case .preparing = follow.state {
                arm(.start, shown: follow.state, counts: Self.firstCounts, step: Self.firstCountStep)
            } else {
                present()
            }
        case "ready":
            arm(.start, shown: shown)
        case "resume":
            // A paused rest simply goes on (nothing is filmed during a rest); a paused exercise starts again with
            // the countdown, in a new video.
            if case .paused(_, resting: true) = follow.state {
                follow.command(.resume, shown: shown)
            } else {
                arm(.resume, shown: shown)
            }
        case "retry":
            if case .recordFailed(let c) = stage { arm(c, shown: armingShown ?? shown) }
        case "norecord":
            if case .recordFailed(let c) = stage {
                unrecordedBlock = true
                stage = .follow
                log("going on without filming this block")
                follow.command(c, shown: armingShown ?? shown)
                present()
            }
        case "skip": follow.command(.skip, shown: shown)
        case "more":
            follow.command(.extendRest, shown: shown)
            // The next exercise is not coming yet: a file started for it holds nothing.
            endPreRoll()
            present()
        case "next":
            if follow.engine.continuous, case .resting = follow.state {
                // "Start now": the rest runs down from a short count while the camera starts the next file.
                follow.shortenRest(to: Self.startNowLead)
                present()
            } else {
                follow.command(.next, shown: shown)
            }
        case "end":
            if stage == .setup { close() } else { follow.command(.end, shown: follow.state) }
        case "finish": close()
        default: break
        }
    }

    // MARK: Ready → the countdown, while the camera starts its file → the movement

    /// `counts` and `step`: the countdown (nil: the usual three short counts).
    private func arm(_ command: FollowAlongCommand, shown: FollowAlongState, counts: Int? = nil, step: Double? = nil) {
        stage = .arming(command)
        armingShown = shown
        armedAt = LivePipeline.hostNow
        armCounts = counts ?? Self.counts
        armStep = step ?? Self.countStep
        armedSegment = nil
        countdown = armCounts
        unrecordedBlock = false
        log("armed: \(command.rawValue)")
        follow.announce(tr("Lower your hand. It starts after the countdown."))
        present()
        // The camera starts its file now, while the count runs and the hand comes down.
        armingStep(now: LivePipeline.hostNow)
    }

    /// With every frame and tick while arming: the file asked for, the count on the screen, and — once the count is
    /// over and the camera has confirmed the file — the movement.
    private func armingStep(now: Double) {
        guard case .arming(let command) = stage, let armed = armedAt else { return }
        // A new file for this start (an earlier one may still be writing its tail: then at the next step).
        if armedSegment == nil, recorder.current == nil {
            let segment = UUID()
            let effects = recorder.start(segment, now: now)
            if !effects.isEmpty {
                armedSegment = segment
                // After a rest ("Try again" for the next exercise) the file belongs to the exercise about to begin.
                addSegment(segment, exercise: command == .next ? follow.engine.shownIndex : nil)
                apply(effects)
                // The camera refused the file at once: the stage has changed (recordFailed).
                guard case .arming = stage else { return }
            }
        }
        // Its file ended before the movement began (the camera could not start it, or stopped by itself): said, not
        // waited for without end.
        if let segment = armedSegment, recorder.current != segment {
            log("the file ended before the exercise began")
            armedSegment = nil
            stage = .recordFailed(command)
            countdown = nil
            notice = tr("The camera did not start recording.")
            present()
            return
        }
        let total = Double(armCounts) * armStep
        let left = total - (now - armed)
        // The count holds on 1 while the camera is late.
        let count = max(1, min(armCounts, Int((left / armStep).rounded(.up))))
        if countdown != count { countdown = count }
        // The camera never became ready: say so rather than wait without end.
        if armedSegment == nil, now - armed > total + Self.cameraWait {
            log("the camera was not ready to record")
            stage = .recordFailed(command)
            countdown = nil
            notice = tr("The camera did not start recording.")
            present()
            return
        }
        // The figure begins only in a file the camera has confirmed (ExerciseRecorder.isRecording).
        guard left <= 0, let segment = armedSegment, recorder.current == segment, recorder.isRecording,
              let since = recordingSince, now - since >= Self.leadIn else { return }
        let shown = armingShown ?? follow.state
        stage = .follow
        countdown = nil
        armedSegment = nil
        playingSegment = segment
        if follow.command(command, shown: shown) {
            movementStarted(segment)
        } else {
            // The session moved on meanwhile (an End from the phone): nothing to film.
            playingSegment = nil
            apply(recorder.stop(.ended))
        }
        present()
    }

    /// The camera confirmed recording. The figure waits for its countdown (armingStep) or for the end of the rest
    /// (followChanged); only the next file of a split block goes straight on.
    private func recordingConfirmed(_ segment: UUID) {
        recordingSince = recorder.segments[segment]?.startHost ?? LivePipeline.hostNow
        if stage == .follow, playingSegment == segment, case .playing = follow.state {
            movementStarted(segment)                       // the next file of a split block: the movement goes on
        }
    }

    // MARK: a continuous session: the next file before the rest ends

    /// With every tick during a continuous session's rest: the next exercise's file is started `preRoll` seconds
    /// before the rest ends, and the rest waits a little if the camera has not confirmed it by then. The recorder
    /// gives up after its own timeout (report(.didNotStart)).
    private func preRollStep(now: Double) {
        guard follow.engine.continuous, stage == .follow, !unrecordedBlock, case .resting(let i) = follow.state,
              let left = follow.restRemainingNow else {
            preRollHeldSince = nil
            return
        }
        // The file started for the next exercise has ended already (the camera could not start it): the person is asked.
        if let pre = preRolled, recorder.current != pre {
            log("the next exercise's file ended before the exercise began")
            preRollFailed()
            return
        }
        if left <= Self.preRoll, preRolled == nil, recorder.current == nil {
            let segment = UUID()
            let effects = recorder.start(segment, now: now)
            if !effects.isEmpty {
                preRolled = segment
                addSegment(segment, exercise: i + 1)
                log("file started before the rest ends")
                apply(effects)
                guard stage == .follow else { return }      // refused at once: the person is asked (recordFailed)
            }
        }
        let confirmed = preRolled != nil && recorder.current == preRolled && recorder.isRecording
            && (recordingSince.map { now - $0 >= Self.leadIn } ?? false)
        guard left <= 0.5, !confirmed else {
            if confirmed { preRollHeldSince = nil }
            return
        }
        // The rest is about to end and no file is confirmed: it waits. A camera that never becomes ready to start one
        // is said, as after the countdown.
        if preRollHeldSince == nil { preRollHeldSince = now }
        if preRolled == nil, let held = preRollHeldSince, now - held > Self.cameraWait {
            log("the camera was not ready to record the next exercise")
            preRollFailed()
            return
        }
        follow.holdRest(atLeast: 0.75)
    }

    /// A continuous session: the next exercise's file did not start. The rest pauses, and the person chooses: try
    /// again (with the countdown), or go on without filming it.
    private func preRollFailed() {
        preRolled = nil
        preRollHeldSince = nil
        follow.command(.pause, shown: follow.state)
        armingShown = follow.state
        stage = .recordFailed(.next)
        notice = tr("The camera did not start recording.")
        present()
    }

    /// A file started ahead of a movement that is not coming now (more rest, a pause, the end): it is ended; holding
    /// no exercise, it is discarded when finished (validate).
    private func endPreRoll() {
        guard let pre = preRolled else { return }
        preRolled = nil
        if recorder.current == pre, playingSegment != pre {
            log("the file started before the rest is not needed")
            apply(recorder.stop(.ended))
        }
    }

    // MARK: the session's transitions

    private func followChanged(_ state: FollowAlongState) {
        let before = shownState
        guard state != before || choices != currentChoices() else { return }
        if case .playing(let i) = before, state != before {
            // The exercise stopped playing: the movement window ends now, the file a moment later.
            movementEnded(at: LivePipeline.hostNow)
            let reason: SegmentEnd
            switch state {
            case .paused: reason = nextStopReason ?? .paused
            case .canceled: reason = .ended
            default: reason = .completed
            }
            nextStopReason = nil
            updateAttempt(i) { a in
                switch state {
                case .paused: break
                case .canceled: a.status = .stopped
                default: a.status = self.follow.engine.outcomes[i].finished ? .completed : .skipped
                }
            }
            if let seg = playingSegment {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(Self.tail * 1_000_000_000))
                    guard let self, self.recorder.current == seg else { return }
                    self.apply(self.recorder.stop(reason))
                }
            }
            playingSegment = nil
            unrecordedBlock = false
            unseenSince = nil
        }
        log("state: \(Self.name(state))")
        if stage == .follow, state != before {
            if case .playing = state, playingSegment == nil {
                // A continuous session: the rest ran out and the next exercise began by itself, in the file started
                // near the end of the rest (the rest waited until the camera had confirmed it).
                if let segment = preRolled, recorder.current == segment {
                    playingSegment = segment
                    preRolled = nil
                    preRollHeldSince = nil
                    if recorder.isRecording {
                        movementStarted(segment)
                    } else {
                        // The rest ran out before the camera confirmed (the app was held up for a moment): the file
                        // is this exercise's all the same, and its movement is marked from the moment the camera
                        // confirms (recordingConfirmed) — late, never unmarked.
                        log("the exercise began before the camera confirmed its file")
                    }
                } else if !unrecordedBlock {
                    log("the exercise began without a recording")
                }
            } else if case .resting = state {
                unseenSince = nil                           // a rest: the picture is watched afresh
            } else {
                endPreRoll()                                // paused, ended: the next exercise is not coming now
            }
        }
        // Ended from the phone while getting ready to record: back to the session's own screens (the end).
        if state.isFinal, stage != .closing, stage != .setup, stage != .follow {
            apply(recorder.stop(.ended))
            countdown = nil
            stage = .follow
        }
        if stage == .follow || state.isFinal { present() }
    }

    private func tick() {
        let now = LivePipeline.hostNow
        apply(recorder.tick(now: now))
        beginPendingFile()
        armingStep(now: now)
        preRollStep(now: now)
        if watchdog?.check(now: now) == .stalled { cameraStalled() }
        if stage == .setup { updateSetupAdvice(now: now) } else if setupAdvice != nil { setupAdvice = nil }
    }

    /// Four times a second while getting into place: the correction to show, held still, and said aloud — the person
    /// is two metres away and may not read the screen. "Good" is said once.
    private func updateSetupAdvice(now: Double) {
        let fresh = lastFrameHost.map { now - $0 < 2 } ?? false
        let issues = setup.report.issues
        let next: ExerciseSetupAdvice?
        switch adviceHold.update(issues: issues.map { (kind: $0.kind.rawValue, severity: $0.severity) }, fresh: fresh, now: now) {
        case .waiting: next = .waiting
        case .correction(let kind):
            next = issues.first(where: { $0.kind.rawValue == kind }).map { .correction(advice: $0.advice, icon: $0.icon) } ?? setupAdvice
        case .good: next = .good
        case .settling: next = nil
        }
        if next != setupAdvice { setupAdvice = next }
        switch setupAdvice {
        case .correction(let advice, _):
            spokeGood = false
            let minor = (issues.first { $0.advice == advice }?.severity ?? 2) < 2
            guard adviceSpeech.shouldSay(advice, minor: minor, now: now) else { break }
            follow.announce(advice)
        case .good:
            guard !spokeGood, practice == nil else { break }
            spokeGood = true
            adviceSpeech.spoke(at: now)
            follow.announce(ExerciseStageWords.goodFraming(upperBody: framing == .upperBody) + " " + tr("Raise a hand and hold it on “I'm in place”."))
        default:
            break
        }
    }

    private static var stalledText: String {
        tr("The camera has stopped sending pictures. The exercise is paused: check the phone, then resume or end.")
    }

    /// No frame at all for a while: a moving exercise pauses (as stepping out of the picture does), and the screens
    /// say why. Nothing resumes by itself.
    private func cameraStalled() {
        log("no camera frames: paused")
        if case .playing = follow.state { follow.command(.pause, shown: follow.state) }
        if problem == nil { problem = Self.stalledText }
    }

    // MARK: live frames

    private func handle(_ r: LiveResult) {
        pose = r.pose
        if aspect != r.aspect { aspect = r.aspect }
        let now = r.hostTime
        lastFrameHost = now
        if watchdog?.sample(at: now) == .recovered {
            log("camera frames again")
            if problem == Self.stalledText { problem = nil }
        }
        if stage == .setup {
            setup.update(r, fieldOfView: camera.fieldOfView, need: framing == .upperBody ? .upperBody : .wholeBody,
                         heightM: store?.album.person?.heightM ?? 1.65, facing: camera.facing, now: CACurrentMediaTime())
        }
        // Who is in view: one person followed for sure, or not (another person, a new person, nobody).
        let participant: InteractionParticipant
        if r.pose == nil {
            participant = .lost
        } else if r.people > 1 {
            participant = .ambiguous
        } else if let s = r.subject, let locked = lockedSubject, s != locked {
            participant = .lost                           // someone else is followed now: control waits
            lockedSubject = s
        } else {
            participant = .locked
            if lockedSubject == nil { lockedSubject = r.subject }
        }
        let sample = InteractionSample(t: now, generation: generation, participant: participant, body: r.pose.map { Self.body($0, aspect: r.aspect) })
        if let c = interaction.update(sample) {
            if let refused = gate.accept(c) {
                log("hand refused: \(c.target) (\(refused))")
            } else {
                log("hand: \(c.target)")
                perform(c.target)
            }
        }
        // Out of view while an exercise plays: pause (the person's way to stop without the phone). The same during a
        // continuous session's rest, so that the next exercise never starts by itself with nobody there.
        let watched: Bool
        switch follow.state {
        case .playing: watched = true
        case .resting: watched = follow.engine.continuous && stage == .follow
        default: watched = false
        }
        if watched {
            if r.pose == nil {
                if unseenSince == nil { unseenSince = now }
                if let u = unseenSince, now - u > Self.outOfViewPause {
                    log("out of view: paused")
                    unseenSince = nil
                    follow.command(.pause, shown: follow.state)
                }
            } else {
                unseenSince = nil
            }
        } else if unseenSince != nil {
            unseenSince = nil
        }
        beginPendingFile()
        armingStep(now: now)
    }

    static func body(_ p: LivePose, aspect: Double) -> InteractionBody {
        func point(_ i: Int) -> InteractionPoint? {
            let k = p[i]
            return k.isVisible ? InteractionPoint(x: Double(k.x) * aspect, y: Double(k.y)) : nil
        }
        return InteractionBody(leftShoulder: point(LJ.lShoulder), rightShoulder: point(LJ.rShoulder),
                               leftHip: point(LJ.lHip), rightHip: point(LJ.rHip),
                               leftWrist: point(LJ.lWrist), rightWrist: point(LJ.rWrist))
    }

    // MARK: the recorder's effects and the camera's files

    private func apply(_ effects: [RecorderEffect]) {
        for e in effects {
            switch e {
            case .beginFile(let id):
                beginFile(id)
            case .endFile(let id):
                // Only the file the camera is writing (or about to): never another file because of a late callback.
                if cameraFile == id || (cameraFile == nil && recorder.current == id) { camera.stopRecording() }
            case .validate(let id):
                validate(id)
            case .commit(let id):
                commit(id)
            case .report(let n):
                report(n)
            }
        }
    }

    /// Ask the camera for file `id`. The camera says a file is finished a moment before it is free for the next one
    /// (CameraController resets `recording` after the callback), and a file given up as too late may still be on its
    /// way: then the file is asked for at the next tick or frame (beginPendingFile), within the recorder's own timeout.
    private func beginFile(_ id: UUID) {
        if camera.recording || camera.preparing {
            pendingFile = id
            return
        }
        pendingFile = nil
        if !camera.beginRecording(fileName: ExerciseSessionStore.videoName(id)) {
            // Not started at all (no space, the camera not ready): given up at once, the person told.
            apply(recorder.tick(now: .infinity))
        }
    }

    private func beginPendingFile() {
        guard let id = pendingFile else { return }
        // Given up meanwhile (the recorder's timeout): nothing to ask for.
        guard recorder.current == id, !recorder.isRecording else {
            pendingFile = nil
            return
        }
        beginFile(id)
    }

    private func fileEvent(_ e: CameraFileEvent) {
        switch e {
        case .started(let url, let host, let exact):
            guard let id = ExerciseSessionStore.segmentID(fromVideo: url.lastPathComponent) else { return }
            cameraFile = id
            apply(recorder.started(id, host: host, exact: exact))
            updateSegment(id) { s in
                if s.startHost == nil || exact { s.startHost = host; s.startExact = exact }
            }
        case .finished(let url, _, let reachedMax):
            guard let id = ExerciseSessionStore.segmentID(fromVideo: url.lastPathComponent) else { return }
            if cameraFile == id { cameraFile = nil }
            // Not asked to stop: recording, or (the next file of a block under way) not even started.
            let unexpected = recorder.current == id && !reachedMax && (recorder.isRecording || recorder.segments[id]?.stage == .starting)
            updateSegment(id) { $0.endHost = LivePipeline.hostNow }
            if reachedMax, playingSegment == id { movementEnded(at: LivePipeline.hostNow) }
            apply(recorder.finished(id, reachedMax: reachedMax))
            if let end = recorder.segments[id]?.end { updateSegment(id) { $0.end = end } }
            if recorder.current == nil { recordingSince = nil }
            if unexpected, case .playing = follow.state {
                // The camera stopped by itself (an interruption): pause the exercise; the file is kept.
                log("recording stopped by the camera: paused")
                follow.command(.pause, shown: follow.state)
            }
        }
    }

    private func report(_ n: RecorderNotice) {
        switch n {
        case .recording(let id):
            notice = nil
            log("recording \(id.uuidString.prefix(8))")
            recordingConfirmed(id)
        case .saving:
            notice = tr("Saving the video…")
        case .saved(let id):
            saved += 1
            updateSegment(id) { $0.status = .saved }
            notice = AnalysisWords.segmentSaved
        case .didNotStart(let id):
            log("recording did not start \(id.uuidString.prefix(8))")
            if case .arming(let c) = stage {
                stage = .recordFailed(c)
                countdown = nil
                present()
            } else if preRolled == id {
                preRollFailed()
            }
            notice = tr("The camera did not start recording.")
        case .discarded(let id):
            log("file without an exercise removed \(id.uuidString.prefix(8))")
            updateSegment(id) { $0.status = .discarded }
        case .failed(let id):
            updateSegment(id) { $0.status = .failed }
            notice = tr("A video could not be saved. Its file is kept on this iPhone.")
        case .split(let id):
            log("file split \(id.uuidString.prefix(8))")
            // The block goes on: the next file at once (no cue; the gap is in the files' times).
            if case .playing = follow.state, let i = follow.engine.index {
                let next = UUID()
                let effects = recorder.start(next, now: LivePipeline.hostNow)
                if !effects.isEmpty {
                    addSegment(next, exercise: i)
                    playingSegment = next
                    apply(effects)
                }
            }
        }
    }

    private func validate(_ id: UUID) {
        let url = LocalFiles.url(ExerciseSessionStore.videoName(id))
        // A file in which the movement never began (a pause, more rest or the end during the countdown) holds no
        // exercise: it is removed, not saved as a video of nothing.
        if let (a, k) = record.segment(id), record.attempts[a].segments[k].movement.isEmpty {
            try? FileManager.default.removeItem(at: url)
            apply(recorder.discard(id))
            return
        }
        updateSegment(id) { $0.status = .saving }
        Task { @MainActor [weak self] in
            let asset = AVURLAsset(url: url)
            let tracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
            let duration = (try? await asset.load(.duration).seconds) ?? 0
            guard let self else { return }
            self.apply(self.recorder.validated(id, ok: !tracks.isEmpty && duration.isFinite && duration > 0))
        }
    }

    private func commit(_ id: UUID) {
        let url = LocalFiles.url(ExerciseSessionStore.videoName(id))
        let link = record.link(for: id)
        try? ExerciseSessionStore.save(record)            // the record first: a crash now still finds the link
        // The video is named after its exercise, and filed as seated or standing.
        let exercise = link.flatMap { l in follow.exercises.first { $0.id == l.exerciseID } }
        let title = exercise?.name.current ?? ""
        let context: RecordingContext? = exercise.map { $0.position == .standing ? .standing : .sitting }
        Task { @MainActor [weak self] in
            guard let self, let store = self.store else { return }
            do {
                try await store.registerRecording(id: id, url: url, recordedDate: Date(), context: context, exercise: link,
                                                  steadiness: self.camera.lastSteadiness, lens: self.camera.lens, title: title)
                self.apply(self.recorder.committed(id, ok: true))
            } catch {
                self.apply(self.recorder.committed(id, ok: false))
            }
        }
    }

    // MARK: the record

    private func addSegment(_ id: UUID, exercise: Int? = nil) {
        guard let i = exercise ?? follow.engine.index ?? follow.engine.shownIndex else { return }
        let a: Int
        if let known = attemptOfExercise[i], record.attempts[known].status == .running {
            a = known
        } else {
            record.attempts.append(ExerciseAttemptRecord(id: UUID(), exerciseID: follow.engine.items[i].exerciseID, ordinal: i,
                                                         cycles: follow.engine.items[i].cycles, startedAt: Date()))
            a = record.attempts.count - 1
            attemptOfExercise[i] = a
        }
        record.attempts[a].segments.append(RecordingSegmentRecord(id: id, fileName: ExerciseSessionStore.videoName(id),
                                                                  nominalFPS: camera.frameRate, landscape: camera.landscape, lens: camera.lens))
        try? ExerciseSessionStore.save(record)
    }

    private func updateSegment(_ id: UUID, _ change: (inout RecordingSegmentRecord) -> Void) {
        guard let (a, s) = record.segment(id) else { return }
        change(&record.attempts[a].segments[s])
        try? ExerciseSessionStore.save(record)
    }

    private func updateAttempt(_ exercise: Int, _ change: (inout ExerciseAttemptRecord) -> Void) {
        guard let a = attemptOfExercise[exercise], record.attempts.indices.contains(a) else { return }
        change(&record.attempts[a])
        try? ExerciseSessionStore.save(record)
    }

    private func movementStarted(_ segment: UUID) {
        let now = LivePipeline.hostNow
        // How the demonstrations run from here on: with the window's start, they label the video's time.
        let engine = follow.engine
        let item = engine.index.flatMap { engine.items.indices.contains($0) ? engine.items[$0] : nil }
        let position = engine.position(at: FollowAlongSession.clock())
        updateSegment(segment) { s in
            let start = s.startHost.map { now - $0 } ?? 0
            var window = MovementWindow(start: max(0, start), end: nil, clock: s.startExact ? "exact" : "estimated")
            window.cycleSeconds = item?.cycleSeconds
            window.rate = engine.pace.rate
            window.position = position
            window.cycles = item?.cycles
            s.movement.append(window)
        }
    }

    private func movementEnded(at now: Double) {
        guard let seg = playingSegment else { return }
        updateSegment(seg) { s in
            guard let start = s.startHost, var w = s.movement.last, w.end == nil else { return }
            w.end = max(w.start, now - start)
            s.movement[s.movement.count - 1] = w
        }
    }

    private func log(_ what: String) {
        record.log(what)
    }

    static func name(_ s: FollowAlongState) -> String {
        switch s {
        case .idle: return "idle"
        case .preparing(let i): return "get ready \(i)"
        case .playing(let i): return "playing \(i)"
        case .resting(let i): return "rest \(i)"
        case .paused(let i, let r): return "paused \(i)\(r ? " (rest)" : "")"
        case .completed: return "completed"
        case .canceled: return "ended"
        }
    }
}
