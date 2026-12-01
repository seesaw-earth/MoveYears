// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The unattended session: one iPhone on a stand, a TV as the screen, the person alone. It does what a helper does
// for each test: shows and says what to do, checks the phone and the light, waits for the person to be in place and
// still, says "Ready…" and gives the start beep, counts, says Stop, notices a possible fall, and saves each test
// with its video like any other. The live pose (LivePose.swift, LiveEvents.swift) only runs the test; the measures
// come from the video's own analysis afterwards, and the timed tests (five chair stands, the 4 m walk, the TUG)
// have no standard value until a person checks their start and end frame by frame (TimingReviewView).
//
// The person moves on: after each result the session waits for Continue, Repeat or Finish (pointed at on the TV or
// tapped on the phone); nothing advances by itself. Interruptions — the app leaving the front (a call, the lock
// button, another app), an audio interruption, the TV disconnecting — pause the session: what was being said stops,
// no timer outlives it, a test that was being measured stops and is kept as stopped (a measurement is never paused
// and resumed), and the session waits for Resume. The fall alarm is never paused.

import Foundation
import AVFoundation
import Combine
import QuartzCore
import UIKit

@MainActor
@Observable
final class UnattendedSession {
    enum Phase: Equatable {
        case placing(UnattendedStation)
        case calibrating(start: Bool)
        case demo
        case waiting
        case running
        case confirming
        case saving
        case result
        /// Interrupted: waiting for Resume (or Skip, or End).
        case paused
        case alert
        case finished
    }

    /// Why the session paused.
    enum PauseReason: Equatable {
        /// The app left the front (a call, the lock button, another app).
        case app
        /// Another sound took the audio (a call, Siri, an alarm).
        case audio
        /// The TV was disconnected.
        case tv
    }

    /// Where Resume picks up.
    private enum ResumeTarget {
        case station(UnattendedStation)
        case step
    }

    enum Confirm: Equatable {
        case count
        case stance
    }

    let person: Person?
    let tier: UnattendedTier
    let steps: [UnattendedStep]
    /// One session: every record of it carries this ID (TestConditions.sessionID).
    let sessionID: UUID
    /// Arm curl: the arm with the weight, and the weight.
    var curlSide = "right"
    var curlWeightKg: Double?

    private(set) var index = 0
    private(set) var phase: Phase = .placing(.seated)
    private(set) var confirm: Confirm?
    /// What the stage shows in big letters, and below it.
    private(set) var headline = ""
    private(set) var detail = ""
    /// Seconds left of a timed part, a live count, and the balance position on show.
    private(set) var secondsLeft: Int?
    private(set) var liveCount: Int?
    private(set) var stanceShown: Stance?
    /// The picture of the room (placing and waiting only) and the pose on it.
    private(set) var pose: LivePose?
    private(set) var aspect = 9.0 / 16
    private(set) var summary: [String] = []
    private(set) var toReview = 0
    private(set) var helpNeeded = false
    /// The End or Done button on the TV (or the stage on the phone): the phone closes the session.
    private(set) var closeRequested = false
    private(set) var pauseReason: PauseReason?
    /// Paused at a test (Skip is offered), not while setting up a station.
    var pausedAtStep: Bool { if case .step = resumeTarget { return true } else { return false } }

    let camera = CameraController()
    let live = LivePipeline()
    let setup = SetupMonitor()
    let remote = PoseRemote()
    let voice = VoiceGuide()

    @ObservationIgnored private let beep = StartBeep()
    @ObservationIgnored private weak var store: LocalStore?
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var cameraConfig: (landscape: Bool, fps: Int)?
    @ObservationIgnored private var lastFrame: LiveFrame?

    // The step being run
    @ObservationIgnored private var ready: LiveReady?
    @ObservationIgnored private var readySince: Double?
    @ObservationIgnored private var readyFrames: [LiveFrame] = []
    @ObservationIgnored private var ref = Double.nan
    @ObservationIgnored private var chairHips: Vec2?
    @ObservationIgnored private var fall: LiveFall?
    @ObservationIgnored private var stands: LiveStands?
    @ObservationIgnored private var tug: LiveTUG?
    @ObservationIgnored private var cross: LiveLineCross?
    @ObservationIgnored private var stance: LiveStance?
    @ObservationIgnored private var knees: LiveKneeLifts?
    @ObservationIgnored private var curls: LiveCurls?
    @ObservationIgnored private var cueHost: Double?
    @ObservationIgnored private var cueSource = "estimated"
    @ObservationIgnored private var endHost: Double?
    @ObservationIgnored private var unseenSince: Double?
    @ObservationIgnored private var recordingURL: URL?
    @ObservationIgnored private var segments: [TaskWindow] = []
    /// What was said and when, by the video's time (the labels of its time; the recording has no sound).
    @ObservationIgnored private var cues: [CheckCue] = []
    @ObservationIgnored private var windows: [BalanceWindow] = []
    @ObservationIgnored private var holds: [StanceHold] = []
    @ObservationIgnored private var stanceIndex = 0
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var walkLines: (start: Double, end: Double)?
    @ObservationIgnored private var calibration: [LiveFrame] = []
    @ObservationIgnored private var stationGoodSince: Double?
    /// When the setup's correction is said aloud (the person is a few metres away: they hear it): a new one 5 s after
    /// the last, the same one after 15 s and three times in all per station, a minor one once (SetupAdviceSpeech).
    @ObservationIgnored private var adviceSpeech = SetupAdviceSpeech(gap: 5, repeatAfter: 15, maxTimes: 3)
    @ObservationIgnored private var alarmTask: Task<Void, Never>?
    @ObservationIgnored private var resumeTarget: ResumeTarget?
    /// An interruption stopped the test being measured: pause once it is saved.
    @ObservationIgnored private var pauseAfterSave: PauseReason?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var hadTV = false

    var step: UnattendedStep? { index < steps.count ? steps[index] : nil }
    var info: CheckInfo? { step.map { CheckCatalog.info($0.kind) } }
    var station: UnattendedStation? {
        if case .placing(let s) = phase { return s }
        return step?.station
    }
    /// The live picture is shown only while setting up: during a test, a mirror would change how people balance and
    /// walk.
    var showsPicture: Bool {
        switch phase {
        case .placing, .calibrating, .waiting: return true
        default: return false
        }
    }

    init(person: Person?, tier: UnattendedTier, kinds: Set<CheckKind>, store: LocalStore, sessionID: UUID = UUID()) {
        self.person = person
        self.tier = tier
        self.sessionID = sessionID
        steps = UnattendedPlan.steps(kinds).filter { $0.station != .table }
        self.store = store
    }

    // MARK: start and end

    func start() {
        VoiceGuide.listening = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        VoiceGuide.activateSession()
        camera.live = live
        live.wantsPicture = false      // the live picture is the camera's own feed (LiveCameraView)
        camera.listensForBeep = VoiceGuide.listening
        live.onResult = { [weak self] r in self?.handle(r) }
        camera.$completedURL.sink { [weak self] url in
            guard let url else { return }
            Task { @MainActor in self?.recordingFinished(url) }
        }.store(in: &cancellables)
        TVDisplay.shared.show(.session(self))
        hadTV = TVDisplay.shared.connected
        // Nobody stands at the phone: with no TV the front camera films, so the phone's screen faces the person.
        // Chosen once; the camera does not change sides during the session.
        camera.facing = CameraLensChooser.facing(selfFilming: true, tvConnected: hadTV)
        UIApplication.shared.isIdleTimerDisabled = true
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.interrupt(.app) }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { self?.interrupt(.audio) }
        })
        // The videos are analysed after the session: the live pose has the phone to itself meanwhile.
        store?.setCaptureActive(true)
        guard let first = steps.first else { finish(); return }
        enterStation(first.station)
    }

    func end() {
        stopTimers()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        alarmTask?.cancel()
        voice.stop()
        beep.stop()
        setup.stop()
        if camera.recording { stopped = true; camera.stopRecording() }
        camera.stopSession()
        live.onResult = nil
        cancellables.removeAll()
        VoiceGuide.listening = false
        TVDisplay.shared.clear(self)
        UIApplication.shared.isIdleTimerDisabled = false
        store?.setCaptureActive(false)
    }

    func requestClose() { closeRequested = true }

    private func finish() {
        stopTimers()
        phase = .finished
        remote.isEnabled = true
        headline = tr("All done. Thank you!")
        detail = toReview > 0
            ? tr("%lld timed tests are waiting for a check: a family member or your doctor looks at the start and the end in each video, frame by frame. Until then they are not counted.", toReview)
            : AnalysisWords.unattendedDone
        voice.say(headline)
    }

    private func stopTimers() {
        tasks.forEach { $0.cancel() }
        tasks = []
    }

    private func after(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        tasks.append(Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            action()
        })
    }

    // MARK: stations

    private func configureCamera(for station: UnattendedStation) {
        let want = (landscape: station == .walking, fps: station == .hands ? 60 : 30)
        if let c = cameraConfig, c == want, camera.running { return }
        if cameraConfig != nil { camera.stopSession() }
        camera.landscape = want.landscape
        camera.frameRate = want.fps
        cameraConfig = want
        live.resetSubject()
        camera.start()
    }

    private func enterStation(_ s: UnattendedStation) {
        stopTimers()
        adviceSpeech.reset()
        phase = .placing(s)
        configureCamera(for: s)
        remote.isEnabled = true
        stationGoodSince = nil
        live.resetSubject()
        switch s {
        case .seated:
            headline = tr("Set up for the seated tests")
            detail = tr("Phone upright on its stand at chest height, about 2 metres in front of the chair, the TV behind it. Sit on the chair, back against it, feet flat.")
        case .hands:
            headline = tr("Move the chair closer")
            detail = tr("For the hand movements, move the chair to about 1 metre from the phone, so your hands are big in the picture. Sit down again.")
        case .standing:
            headline = tr("Set up for the standing tests")
            detail = tr("The chair stays where it is, its back against the wall. The counter is beside you, within reach. Sit on the chair to begin.")
        case .walking:
            headline = tr("Set up for the walks")
            detail = tr("Turn the phone on its side and put it 3 to 4 metres to the side of the walking path, level with the middle of the 4 metres. The chair for the TUG stands at the start line.")
        case .table:
            break
        }
        voice.say(headline + ". " + detail)
    }

    /// The station is set up: from the TV's button, the phone, or after the check has been good for a few seconds.
    func stationReady() {
        guard case .placing(let s) = phase else { return }
        if s == .walking && walkLines == nil {
            beginCalibration(start: true)
        } else {
            beginStep()
        }
    }

    // MARK: the walking path

    private func beginCalibration(start: Bool) {
        phase = .calibrating(start: start)
        calibration = []
        ready = LiveReady(.standing)
        headline = start ? tr("Stand at the start line") : tr("Now stand on the 4 m line")
        detail = start ? tr("Toes touching the first strip of tape, facing along the path. Stand still for a moment.")
                       : tr("Walk to the second strip and stand with your heels on it, facing the same way. Stand still for a moment.")
        voice.say(detail)
    }

    private func calibrationFrame(_ f: LiveFrame) {
        guard case .calibrating(let start) = phase, let ready, !voice.speaking else { return }
        calibration.append(f)
        if calibration.count > 40 { calibration.removeFirst() }
        guard ready.update(f.t, f.j) else { return }
        let x = Live.standPlace(Array(calibration.suffix(20)))
        if start {
            walkLines = (x, .nan)
            beginCalibration(start: false)
        } else if let lines = walkLines {
            walkLines = (lines.start, x)
            if abs(x - lines.start) < 0.15 {
                walkLines = nil
                voice.say(tr("The two lines look too close together in the picture. Move the phone back a little and stand at the start line again."))
                beginCalibration(start: true)
                return
            }
            voice.say(tr("Thank you. Go back to the start line."))
            after(4) { [weak self] in self?.beginStep() }
        }
    }

    // MARK: a step

    private func resetStep() {
        ready = nil; readySince = nil; readyFrames = []
        stands = nil; tug = nil; cross = nil; stance = nil; knees = nil; curls = nil
        cueHost = nil; cueSource = "estimated"; endHost = nil; unseenSince = nil
        segments = []; cues = []; windows = []; holds = []; stanceIndex = 0; stopped = false
        secondsLeft = nil; liveCount = nil; stanceShown = nil; confirm = nil
        camera.beepListener.disarm()
    }

    private func beginStep() {
        stopTimers()
        guard let step else { finish(); return }
        resetStep()
        if step.kind == .heelToeWalk && !heelToeGateOpen() {
            summary.append(tr("Standing on the toes and heels: left out (the half-step position was not held for 10 seconds)."))
            next()
            return
        }
        phase = .demo
        remote.isEnabled = true
        headline = CheckCatalog.info(step.kind).title
        detail = Self.instruction(step)
        voice.say(detail, onFinish: { [weak self] in self?.waitForStart() })
    }

    private func heelToeGateOpen() -> Bool {
        if let b = holds(for: .balance), b.contains(where: { $0.stance == Stance.semiTandem.rawValue && $0.completed }) { return true }
        let balance = (store?.album.checks ?? []).filter { $0.kind == .balance }.sorted { $0.date > $1.date }
        return CheckCatalog.gateOpen(.heelToeWalk, balance)
    }

    @ObservationIgnored private var savedHolds: [CheckKind: [StanceHold]] = [:]
    private func holds(for kind: CheckKind) -> [StanceHold]? { savedHolds[kind] }

    private func waitForStart() {
        guard phase == .demo, let step else { return }
        phase = .waiting
        remote.isEnabled = true
        ready = LiveReady(step.startPosture)
        readySince = nil
        readyFrames = []
        headline = step.startPosture == .standing ? tr("Stand still in the starting position") : tr("Sit still in the starting position")
        detail = tr("The test starts by itself when you are still. To skip it, raise a hand and point at Skip.")
        after(45) { [weak self] in
            guard let self, self.phase == .waiting else { return }
            self.voice.say(tr("When you are ready, keep still for a moment and the test will start."))
        }
    }

    /// The person is in place and still: record, then the test's own script.
    private func startRecording() {
        guard phase == .waiting, let ready else { return }
        ref = ready.ref
        chairHips = ready.hips
        fall = LiveFall(ref: ref)
        phase = .running
        remote.isEnabled = false
        headline = tr("Recording…")
        detail = ""
        camera.beginRecording()
        tasks.append(Task { @MainActor [weak self] in
            var started = false
            for _ in 0..<40 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard let self, !Task.isCancelled else { return }
                if self.camera.recording { started = true; break }
            }
            guard let self, !Task.isCancelled else { return }
            if started { self.runScript() } else { self.abort(tr("The recording could not start.")) }
        })
    }

    /// "Ready…", the beep and "Go!". `then` runs at the beep (the clock's start).
    private func go(_ then: @escaping @MainActor () -> Void) {
        voice.say(tr("Ready…"), onFinish: { [weak self] in
            guard let self, self.phase == .running else { return }
            let now = LivePipeline.hostNow
            let expected = self.beep.play()
            self.camera.beepListener.arm(from: now, to: now + 2.5)
            self.cueHost = expected
            self.cueSource = "estimated"
            self.voice.say(tr("Go!"), slow: false)
            then()
            self.after(2.6) { [weak self] in
                guard let self, let heard = self.camera.beepListener.heardAt else { return }
                self.cueHost = heard
                self.cueSource = "heard"
            }
        })
    }

    private func videoTime(_ host: Double?) -> Double? {
        host.flatMap { camera.videoTime(ofHost: $0) }
    }

    private func countdown(_ seconds: Int) {
        secondsLeft = seconds
        for k in 1...seconds {
            after(Double(k)) { [weak self] in self?.secondsLeft = seconds - k }
        }
    }

    private func runScript() {
        guard let step else { return }
        let kind = step.kind
        switch kind {
        case .chair5:
            headline = tr("Five times: stand up fully, sit down")
            go { [weak self] in
                guard let self else { return }
                self.stands = LiveStands(ref: self.ref, target: 5)
                self.liveCount = 0
                self.after(60) { [weak self] in self?.endTimed(stop: true) }
            }
        case .chair30, .armCurl:
            headline = kind == .chair30 ? tr("Stand up and sit down, as many times as you can") : tr("Curl the weight, as many times as you can")
            go { [weak self] in
                guard let self else { return }
                if kind == .chair30 { self.stands = LiveStands(ref: self.ref, target: nil) }
                else { self.curls = LiveCurls(readyFrames: self.readyFrames, side: self.curlSide) }
                self.liveCount = 0
                self.countdown(30)
                self.after(30) { [weak self] in
                    self?.voice.say(tr("Stop."), slow: false)
                    self?.endHost = self?.cueHost.map { $0 + 30 }
                    self?.after(1.5) { [weak self] in self?.stopRecording() }
                }
            }
        case .step2min:
            headline = tr("Step in place: each knee up to the middle of the thigh")
            go { [weak self] in
                guard let self else { return }
                self.knees = LiveKneeLifts(readyFrames: self.readyFrames, side: "right")
                self.liveCount = 0
                self.countdown(120)
                self.after(60) { [weak self] in self?.voice.say(tr("One minute has passed."), slow: false) }
                self.after(90) { [weak self] in self?.voice.say(tr("Thirty seconds left."), slow: false) }
                self.after(120) { [weak self] in
                    self?.voice.say(tr("Stop."), slow: false)
                    self?.after(1.5) { [weak self] in self?.stopRecording() }
                }
            }
        case .balance:
            runStance(0)
        case .walk4m:
            headline = tr("Walk at your usual pace, past the second line")
            go { [weak self] in
                guard let self, let lines = self.walkLines else { return }
                self.cross = LiveLineCross(startX: lines.start, endX: lines.end)
                self.after(40) { [weak self] in self?.endTimed(stop: true) }
            }
        case .tug:
            headline = tr("Stand up, walk to the mark, turn, walk back and sit down")
            go { [weak self] in
                guard let self else { return }
                self.tug = LiveTUG(ref: self.ref, chairHips: self.chairHips ?? Vec2(.nan, .nan))
                self.after(90) { [weak self] in self?.endTimed(stop: true) }
            }
        case .tremor:
            headline = tr("Hands resting on your thighs, relaxed")
            cueHost = LivePipeline.hostNow
            countdown(44)
            after(20) { [weak self] in
                self?.headline = tr("Both arms straight out in front, palms down")
                self?.voice.say(tr("Now hold both arms straight out in front of you, palms down, and keep them there."))
            }
            after(44) { [weak self] in
                self?.voice.say(tr("Thank you. You can relax."))
                self?.after(1.5) { [weak self] in self?.stopRecording() }
            }
        case .sitReach, .backScratch:
            // Senior Fitness Test: one practice and two trials, at the app's prompts (nobody taps Finished).
            cueHost = LivePipeline.hostNow
            headline = tr("First, a practice try")
            voice.say(tr("First, a practice try. Reach slowly, hold for two seconds, and come back."))
            after(15) { [weak self] in
                self?.headline = tr("The first measured try")
                self?.voice.say(tr("Now the first measured try."))
            }
            after(30) { [weak self] in
                self?.headline = tr("The second measured try")
                self?.voice.say(tr("And the second measured try."))
            }
            after(45) { [weak self] in
                self?.voice.say(tr("Thank you. You can relax."))
                self?.after(1.5) { [weak self] in self?.stopRecording() }
            }
        case .armDrift, .handMoves, .footMoves, .heelToeWalk:
            cueHost = LivePipeline.hostNow
            runPart(0)
        default:
            abort(tr("This test is not done in the unattended mode."))
        }
    }

    // MARK: parts (neurological tests; toes and heels in place)

    private var parts: [NeuroPart] {
        guard let kind = step?.kind else { return [] }
        if kind == .heelToeWalk {
            return [NeuroPart(task: "toe_walk", side: "both",
                              say: tr("Hold the counter with one hand. When you hear Go, rise up on your toes, as high as you can, and stay there until you hear Stop."),
                              seconds: 10, go: true, after: tr("Stop, and come down."), title: tr("On the toes, holding the counter")),
                    NeuroPart(task: "heel_walk", side: "both",
                              say: tr("Still holding the counter: when you hear Go, lift the front of your feet and stand on your heels until you hear Stop."),
                              seconds: 10, go: true, after: tr("Stop, and come down."), title: tr("On the heels, holding the counter"))]
        }
        return NeuroPart.script(kind)
    }

    private func runPart(_ i: Int) {
        guard phase == .running else { return }
        let all = parts
        guard i < all.count else {
            after(1) { [weak self] in self?.stopRecording() }
            return
        }
        let p = all[i]
        headline = p.title
        let begin: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            let s = self.videoTime(p.go ? self.cueHost : LivePipeline.hostNow) ?? 0
            self.segments.append(TaskWindow(task: p.task, side: p.side, start: s, planned: p.seconds ?? 10))
            self.cues.append(CheckCue(t: s, kind: "go", part: i))
            self.cues.append(CheckCue(t: s + (p.seconds ?? 10), kind: "stop", part: i))
            self.countdown(Int(p.seconds ?? 10))
            self.after(p.seconds ?? 10) { [weak self] in
                guard let self else { return }
                if let a = p.after { self.voice.say(a, slow: false) }
                self.after(2) { [weak self] in self?.runPart(i + 1) }
            }
        }
        if let said = videoTime(LivePipeline.hostNow) { cues.append(CheckCue(t: said, kind: "say", part: i)) }
        voice.say(p.say, onFinish: { [weak self] in
            guard let self, self.phase == .running else { return }
            if p.go { self.go(begin) } else { begin() }
        })
    }

    // MARK: balance

    private let stances: [Stance] = Stance.sequence(alone: true)

    private func runStance(_ i: Int) {
        guard phase == .running else { return }
        guard i < stances.count else {
            after(1) { [weak self] in self?.stopRecording() }
            return
        }
        stanceIndex = i
        let s = stances[i]
        stanceShown = s
        headline = s.title
        stance = nil
        voice.say(s.spoken + " " + tr("Hold the position until you hear Stop."), onFinish: { [weak self] in
            guard let self else { return }
            self.after(2) { [weak self] in
                self?.go { [weak self] in
                    guard let self, let cue = self.cueHost else { return }
                    self.stance = LiveStance(ref: self.ref, start: cue)
                    self.windows.append(BalanceWindow(stance: s.rawValue, start: self.videoTime(cue) ?? 0, planned: 10))
                    self.countdown(10)
                    self.after(10.05) { [weak self] in self?.endStance(lostAt: nil) }
                }
            }
        })
    }

    private func endStance(lostAt: Double?) {
        guard phase == .running, let st = stance else { return }
        stance = nil
        stopTimers()
        secondsLeft = nil
        let held = lostAt.map { max(0, $0 - st.start) } ?? 10
        voice.say(tr("Stop."), slow: false)
        if lostAt != nil {
            holds.append(StanceHold(stance: stances[stanceIndex].rawValue, seconds: (held * 100).rounded() / 100, completed: false))
            after(1.5) { [weak self] in self?.stopRecording() }
            return
        }
        // Held to the end as far as the camera could tell: the person confirms, as when testing alone.
        confirm = .stance
        phase = .confirming
        remote.isEnabled = true
        headline = tr("Did you hold it for the full ten seconds without moving your feet or holding on?")
        voice.say(headline)
    }

    /// The person's answer for a position the camera saw held: 10, 5 (3 to 9 s) or 1 (less than 3 s).
    func answerStance(_ seconds: Double) {
        guard confirm == .stance else { return }
        confirm = nil
        phase = .running
        remote.isEnabled = false
        holds.append(StanceHold(stance: stances[stanceIndex].rawValue, seconds: seconds, completed: seconds >= 10))
        if seconds >= 10 {
            runStance(stanceIndex + 1)
        } else {
            after(0.5) { [weak self] in self?.stopRecording() }
        }
    }

    // MARK: ends

    /// Timed tests: the live end, or the time limit.
    private func endTimed(stop timedOut: Bool) {
        guard phase == .running, let kind = step?.kind else { return }
        stopTimers()
        if timedOut && endHost == nil {
            voice.say(tr("Thank you. We stop here."))
        } else {
            switch kind {
            case .chair5: voice.say(tr("Stop."), slow: false)
            case .walk4m: voice.say(tr("Good. You can stop and turn around."))
            default: voice.say(tr("Thank you."))
            }
        }
        after(1.5) { [weak self] in self?.stopRecording() }
    }

    private func stopRecording() {
        guard camera.recording else { return }
        stopTimers()
        phase = .saving
        secondsLeft = nil
        headline = tr("Saving…")
        camera.stopRecording()
    }

    private func abort(_ reason: String) {
        stopTimers()
        voice.say(reason)
        stopped = true
        if camera.recording { stopRecording() } else { next() }
    }

    private func recordingFinished(_ url: URL) {
        guard let step else { return }
        if phase == .confirming && confirm == .count { recordingURL = url; return }
        if [.chair30, .armCurl, .step2min].contains(step.kind) && !stopped && phase != .alert {
            // The person checks the count first.
            recordingURL = url
            confirm = .count
            phase = .confirming
            remote.isEnabled = true
            headline = tr("Is this the number you counted?")
            voice.say(tr("I counted %lld. If that is not right, point at minus or plus to change it, then at OK.", liveCount ?? 0))
            return
        }
        save(url: url, count: nil)
    }

    func adjustCount(_ delta: Int) {
        guard confirm == .count else { return }
        liveCount = max(0, (liveCount ?? 0) + delta)
    }

    func confirmCount() {
        guard confirm == .count, let url = recordingURL else { return }
        confirm = nil
        save(url: url, count: liveCount ?? 0)
    }

    private func save(url: URL, count: Int?) {
        guard let step, let store else { return }
        // A possible fall: the recording is kept for the doctor, and the alarm stays on the screen.
        let alerting = phase == .alert
        // Paused by an interruption: the stopped test is kept and the session stays paused.
        let paused = phase == .paused
        if !alerting && !paused {
            phase = .saving
            remote.isEnabled = false
        }
        var c = TestConditions()
        c.tester = .selfAlone
        c.unattended = true
        c.walkingAid = tier == .green ? .none : (person?.walkingAid ?? .none)
        c.trial = step.trial
        c.sessionID = sessionID
        c.cueOffset = videoTime(cueHost)
        if [.chair5, .chair30].contains(step.kind) { c.chairHasArms = false }
        if step.kind == .tug { c.chairHasArms = true }
        if !windows.isEmpty { c.windows = windows }
        if !segments.isEmpty { c.segments = segments }
        if !cues.isEmpty { c.cues = cues }
        if step.kind == .heelToeWalk { c.inPlace = true }
        if step.kind == .armCurl { c.side = curlSide; c.weightKg = curlWeightKg }
        var timed = TimedResult()
        var hasTimed = false
        if step.reviewed {
            c.proposed = VideoTimingProposal(start: c.cueOffset, startSource: cueSource, end: videoTime(endHost),
                                             armsSeen: step.kind == .chair5 ? (stands?.armsUsedAt != nil) : nil)
            toReview += stopped ? 0 : 1
        }
        if let count {
            timed.count = count
            hasTimed = true
        }
        if step.kind == .balance && !holds.isEmpty {
            timed.stances = holds
            hasTimed = true
            savedHolds[.balance] = holds
        }
        // Stopped while it ran: kept for the doctor, but an interruption — no value, not an inability (CheckSummary.eligible).
        let record = CheckRecord(date: Date(), kind: step.kind, conditions: c, timed: hasTimed ? timed : nil,
                                 stopped: stopped ? true : nil, interrupted: stopped ? true : nil)
        let line = resultLine(step, count: count)
        // The lens this file was filmed with, read now: the next station may set the camera up again.
        let lens = camera.lens
        Task { @MainActor [weak self] in
            do {
                _ = try await store.saveTestRecording(url: url, record: record, steadiness: nil, lens: lens)
            } catch {
                store.saveCheck(record)
            }
            guard let self else { return }
            self.summary.append(line)
            // Never over the fall alarm (even one raised while saving), never over a pause.
            guard !alerting, self.phase != .alert, !paused else { return }
            if let reason = self.pauseAfterSave {
                self.pauseAfterSave = nil
                self.pause(reason, resume: .step, stoppedTest: true)
            } else if self.phase != .paused {
                self.showResult(line)
            }
        }
    }

    private func resultLine(_ step: UnattendedStep, count: Int?) -> String {
        let title = CheckCatalog.info(step.kind).title
        if stopped { return tr("%@: stopped", title) }
        if let count { return tr("%1$@: %2$lld", title, count) }
        if step.kind == .balance {
            let held = holds.filter(\.completed).count
            return tr("%1$@: %2$lld of %3$lld positions held", title, held, stances.count)
        }
        if step.reviewed {
            if let s = videoTime(cueHost), let e = videoTime(endHost), e > s {
                return tr("%1$@: about %2$@ (to be checked)", title, CheckCatalog.seconds(e - s))
            }
            return tr("%@: to be checked", title)
        }
        return tr("%@: recorded", title)
    }

    /// The result, and a wait for the person: Continue, Repeat or Finish. Nothing moves on by itself.
    private func showResult(_ line: String) {
        phase = .result
        remote.isEnabled = true
        headline = line
        detail = step?.reviewed == true
            ? tr("Timed from the video. It counts once someone has checked the start and the end.")
            : ""
        voice.say(line + " " + tr("Point at Continue when you are ready, or at Repeat to do it again."))
        after(60) { [weak self] in
            guard let self, self.phase == .result else { return }
            self.voice.say(tr("When you are ready, point at Continue."))
        }
    }

    /// Finish after a result: the remaining tests are left for another day, the summary is shown.
    func finishNow() {
        guard phase == .result || (phase == .paused && pausedAtStep) else { return }
        let left = max(0, steps.count - index - (phase == .result ? 1 : 0))
        if left > 0 { summary.append(tr("Finished early: %lld tests left for another day.", left)) }
        pauseReason = nil
        resumeTarget = nil
        index = steps.count
        finish()
    }

    // MARK: interruptions

    /// The app left the front, the audio was taken, or the TV went: pause safely and wait for the person.
    func interrupt(_ reason: PauseReason) {
        switch phase {
        case .alert, .finished, .paused:
            // The fall alarm keeps going; a finished or paused session has nothing left running.
            return
        case .placing(let s):
            pause(reason, resume: .station(s), stoppedTest: false)
        case .calibrating:
            walkLines = nil
            pause(reason, resume: .station(.walking), stoppedTest: false)
        case .demo, .waiting:
            pause(reason, resume: .step, stoppedTest: false)
        case .running:
            // A measurement is not paused and resumed: the test stops, is kept as stopped, and the session pauses
            // once the video is saved.
            stopTimers()
            voice.stop()
            stopped = true
            if camera.recording {
                pauseAfterSave = reason
                stopRecording()
            } else {
                pause(reason, resume: .step, stoppedTest: true)
            }
        case .confirming, .saving, .result:
            // Already waiting for the person (or saving what was recorded): only silence what was being said.
            if phase == .result { stopTimers() }
            voice.stop()
        }
    }

    /// The TV came or went (UnattendedRunView). Going: pause. Coming back: nothing starts by itself.
    func tvChanged(connected: Bool) {
        if connected { hadTV = true; return }
        guard hadTV else { return }
        interrupt(.tv)
    }

    private func pause(_ reason: PauseReason, resume: ResumeTarget, stoppedTest: Bool) {
        stopTimers()
        voice.stop()
        if camera.recording {
            stopped = true
            camera.stopRecording()
        }
        camera.beepListener.disarm()
        phase = .paused
        pauseReason = reason
        resumeTarget = resume
        remote.isEnabled = true
        secondsLeft = nil
        liveCount = nil
        stanceShown = nil
        headline = tr("Paused")
        let why: String
        switch reason {
        case .app: why = tr("MoveYears left the screen.")
        case .audio: why = tr("Another sound interrupted, for example a call.")
        case .tv: why = tr("The TV was disconnected. Connect it again, or carry on with the phone's screen.")
        }
        detail = why + (stoppedTest ? " " + tr("The test that was running stopped and is kept as stopped.") : "")
            + " " + tr("Point at Resume, or tap it on the phone, when you are ready.")
        // Said only when it can be heard: the app is still in front and the audio is free.
        if reason == .tv { voice.say(headline + ". " + detail) }
    }

    /// Resume after a pause: the station's setup again, or the test from its demonstration.
    func resume() {
        guard phase == .paused, let target = resumeTarget else { return }
        pauseReason = nil
        resumeTarget = nil
        switch target {
        case .station(let s):
            enterStation(s)
        case .step:
            if let s = step?.station { configureCamera(for: s) }
            beginStep()
        }
    }

    func next() {
        stopTimers()
        let current = step?.station
        index += 1
        guard let step else { finish(); return }
        if step.station != current {
            enterStation(step.station)
        } else {
            beginStep()
        }
    }

    func again() {
        guard phase == .result else { return }
        stopTimers()
        beginStep()
    }

    func skip() {
        guard [.demo, .waiting, .result].contains(phase) || (phase == .paused && pausedAtStep) else { return }
        if [.demo, .waiting].contains(phase), let s = step { summary.append(tr("%@: skipped", CheckCatalog.info(s.kind).title)) }
        pauseReason = nil
        resumeTarget = nil
        next()
    }

    // MARK: a possible fall

    private func raiseAlarm() {
        stopTimers()
        if camera.recording { stopped = true; camera.stopRecording() }
        phase = .alert
        helpNeeded = true
        remote.isEnabled = true
        headline = tr("Are you all right?")
        detail = tr("It looks as if you may have fallen. If you are all right, raise a hand and point at I'm all right, or tap it on the phone. If you are hurt, call for help: say it loudly, use your watch or phone, or the emergency number.")
        voice.say(headline + " " + detail)
        alarmTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            while let self, !Task.isCancelled, self.phase == .alert {
                self.beep.play()
                self.voice.say(tr("Help is needed here."), slow: false)
                try? await Task.sleep(nanoseconds: 4_000_000_000)
            }
        }
    }

    func allRight() {
        guard phase == .alert else { return }
        alarmTask?.cancel()
        helpNeeded = false
        summary.append(tr("A possible fall was noticed; the session stopped."))
        voice.say(tr("Good. We stop the tests here for today. If you feel unwell, contact your doctor."))
        finish()
    }

    // MARK: live frames

    private func handle(_ r: LiveResult) {
        pose = r.pose
        aspect = r.aspect
        let now = CACurrentMediaTime()
        remote.update(pose: r.pose, aspect: r.aspect, mirrored: TVDisplay.shared.mirror, now: now)
        if let station, case .placing = phase {
            setup.update(r, fieldOfView: camera.fieldOfView, need: station.need, heightM: person?.heightM ?? 1.65, facing: camera.facing, now: now)
        } else if phase == .waiting || phase == .calibrating(start: true) || phase == .calibrating(start: false) {
            setup.update(r, fieldOfView: camera.fieldOfView, need: station?.need ?? .wholeBody, heightM: person?.heightM ?? 1.65, facing: camera.facing, now: now)
        }
        let frame = r.pose.map { LiveFrame(t: r.hostTime, j: $0.frame(aspect: r.aspect)) }
        if let frame { lastFrame = frame }
        // A recording that began after the pause (the camera starts a moment after it is asked): stop it.
        if phase == .paused, camera.recording {
            stopped = true
            camera.stopRecording()
        }

        // A possible fall: whenever the reference size is known
        if let fall, let frame, phase != .alert, phase != .finished {
            fall.update(frame.t, frame.j)
            if fall.alarmAt != nil { raiseAlarm(); return }
        } else if let fall, frame == nil, phase == .running {
            fall.update(r.hostTime, Array(repeating: Vec2(.nan, .nan), count: LJ.count))
            if fall.alarmAt != nil { raiseAlarm(); return }
        }

        switch phase {
        case .placing:
            // The correction on the screen, also said — never over another voice, and not to nag (SetupAdviceSpeech).
            if let issue = setup.report.top, !voice.speaking,
               adviceSpeech.shouldSay(issue.advice, minor: issue.severity < 2, now: r.hostTime) {
                voice.say(issue.advice)
            }
            // Good for three seconds and the person in place: go on by itself.
            if setup.report.isGood, !voice.speaking {
                if stationGoodSince == nil { stationGoodSince = r.hostTime }
                if let since = stationGoodSince, r.hostTime - since > 3 { stationReady() }
            } else {
                stationGoodSince = nil
            }
        case .calibrating:
            if let frame { calibrationFrame(frame) }
        case .waiting:
            guard let frame, let ready, !voice.speaking else { return }
            readyFrames.append(frame)
            if readyFrames.count > 45 { readyFrames.removeFirst() }
            if ready.update(frame.t, frame.j) { startRecording() }
        case .running:
            guard let frame else {
                if unseenSince == nil { unseenSince = r.hostTime }
                if let u = unseenSince, r.hostTime - u > 6, camera.recording { abort(tr("I cannot see you any more, so this test stops here.")) }
                return
            }
            unseenSince = nil
            runningFrame(frame)
        default:
            break
        }
    }

    private func runningFrame(_ f: LiveFrame) {
        if let stands {
            stands.update(f.t, f.j)
            let inTime = stands.times.filter { t in cueHost.map { t <= $0 + 30 } ?? true }
            liveCount = step?.kind == .chair5 ? stands.times.count : inTime.count
            if step?.kind == .chair5, let done = stands.doneAt, endHost == nil {
                endHost = done
                endTimed(stop: false)
            }
        }
        if let curls {
            curls.update(f.t, f.j)
            liveCount = curls.times.filter { t in cueHost.map { t <= $0 + 30 } ?? true }.count
        }
        if let knees {
            knees.update(f.t, f.j)
            liveCount = knees.times.count
        }
        if let cross {
            cross.update(f.t, f.j)
            if let c = cross.crossAt, endHost == nil {
                endHost = c
                endTimed(stop: false)
            }
        }
        if let tug {
            tug.update(f.t, f.j)
            if let e = tug.endAt, endHost == nil {
                endHost = e
                endTimed(stop: false)
            }
        }
        if let stance {
            stance.update(f.t, f.j)
            if let lost = stance.lostAt { endStance(lostAt: lost) }
        }
    }

    // MARK: what is said

    static func instruction(_ step: UnattendedStep) -> String {
        switch step.kind {
        case .chair5:
            return tr("Sit in the middle of the chair, back straight, arms crossed over your chest. When you hear Go, stand up fully and sit down again, five times, as quickly as you safely can, without using your arms.")
        case .chair30:
            return tr("Sit in the middle of the chair, arms crossed over your chest. When you hear Go, stand up fully and sit down again, as many times as you can in 30 seconds. Count them yourself as you go.")
        case .armCurl:
            return tr("Sit on the chair with the weight in your hand, the arm hanging straight down. When you hear Go, curl the weight up and lower it all the way, as many times as you can in 30 seconds. Count them as you go.")
        case .step2min:
            return tr("Stand beside the counter; you may rest a hand on it. When you hear Go, step in place, lifting each knee to the middle of the thigh, for two minutes. Rest if you need to; the time keeps running.")
        case .balance:
            return tr("Three positions, ten seconds each, beside the counter. Hold the counter only if you start to lose your balance: that ends the position. Eyes open, look at a point on the wall.")
        case .walk4m:
            return step.trial == 1
                ? tr("Stand with your toes touching the start line. When you hear Go, walk at your usual pace, as if walking down the street, and keep going past the second line. You will walk twice.")
                : tr("The second walk. Stand with your toes touching the start line again; walk at your usual pace when you hear Go.")
        case .tug:
            return tr("Sit on the chair at the start, back against it. When you hear Go, stand up, walk at your usual pace to the mark 3 metres away, turn around, walk back and sit down again. Use your usual walking aid if you have one.")
        case .heelToeWalk:
            return tr("Standing on your toes, then on your heels, holding the counter. Do this only if it feels safe.")
        default:
            return CheckCatalog.info(step.kind).spoken
        }
    }
}
