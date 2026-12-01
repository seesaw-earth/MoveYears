// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// A Follow Along session as it runs: the engine (FollowAlong.swift) on one monotonic clock, one ticker while
// something moves or a rest runs down, the spoken cues and their text, and the interruptions.
//
// - One ticker at most (made when the state needs it, cancelled the moment it does not), so no timer outlives a
//   pause, a skip or the end, and nothing is said late: every transition that changes what is current stops speech.
// - Interruptions pause and silence: the app leaving the front (a call, the lock button, Control Center, another
//   app), an audio interruption, and — from the screen — a TV connecting or disconnecting. Nothing resumes by itself.
// - The voice is the session's own VoiceGuide, apart from the tests' (no start beeps, no timing), and only if the
//   person chose spoken cues; with VoiceOver on, the cue goes to VoiceOver instead, so two voices never overlap. The
//   text of every cue is on the screen either way.
// - No camera, no microphone, no pose model, no recording. The screen stays awake while the session is open.

import Foundation
import Combine
import UIKit
import AVFAudio

@MainActor
final class FollowAlongSession: ObservableObject, Identifiable {
    let id = UUID()
    /// The routine's name, or the exercise's.
    let title: String
    /// The exercises, in the session's order (as the engine's items).
    let exercises: [Exercise]
    @Published private(set) var engine: FollowAlongEngine
    /// The session's clock at the last update (the screen's countdowns read it).
    @Published private(set) var now: TimeInterval
    /// The last cue, as text (shown whether or not it is spoken).
    @Published private(set) var caption = ""
    @Published var spokenCues: Bool {
        didSet {
            UserDefaults.standard.set(spokenCues, forKey: FollowAlong.spokenKey)
            if !spokenCues { voice.stop() }
            project()
        }
    }
    /// What the screens show, published only when it changes (ExerciseStageMapper.swift): screens observe this rather
    /// than the session, whose clock changes four times a second while something moves.
    let screen = ExerciseStageModel()

    private let voice = VoiceGuide()
    private var ticker: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private var open = false

    static func clock() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// `exercises` and `items` in the same order (one item per exercise). `continuous`: the person chose that each
    /// exercise after the first starts by itself when the rest before it ends (FollowAlongEngine.continuous).
    /// `coaching`: the exercise's own words are said too (ExerciseCoach): how it goes, and a reminder now and then.
    init(title: String, exercises: [Exercise], items: [FollowAlongItem], pace: FollowAlongPace, continuous: Bool = false, coaching: Bool = false) {
        precondition(exercises.count == items.count)
        self.title = title
        self.exercises = exercises
        engine = FollowAlongEngine(items: items, pace: pace, continuous: continuous, coaching: coaching)
        now = Self.clock()
        spokenCues = UserDefaults.standard.object(forKey: FollowAlong.spokenKey) as? Bool ?? FollowAlong.spokenDefault
        voice.respectsSetting = false
        project()
    }

    deinit {
        ticker?.cancel()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: reading

    var state: FollowAlongState { engine.state }
    var figure: FollowAlongFigure? { engine.figure(at: now) }
    var current: Exercise? { engine.index.map { exercises[$0] } }
    var shown: Exercise? { engine.shownIndex.map { exercises[$0] } }
    var pace: FollowAlongPace { engine.pace }

    // MARK: the person's actions

    /// The setup is done: the session opens (Get ready for the first exercise).
    func begin() {
        guard !open, engine.state == .idle else { return }
        open = true
        Perf.event("Follow Along session started")
        UIApplication.shared.isIdleTimerDisabled = true
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.interrupt() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { self?.interrupt() }
        })
        act { $0.begin(now: $1) }
    }

    /// A button pressed for the state it showed (FollowAlongEngine.perform): ignored, returning false, when the
    /// session has moved on since — every button of the phone's screens and of the remote goes through here.
    @discardableResult
    func command(_ c: FollowAlongCommand, shown: FollowAlongState) -> Bool {
        let t = Self.clock()
        guard let effects = engine.perform(c, shown: shown, now: t) else { return false }
        now = t
        perform(effects)
        updateTicker()
        project()
        return true
    }

    /// The same, from a screen built from the stage projection: the press also carries the state revision it was shown
    /// with, so a press from an earlier visit to the same state does nothing (Pause and End always apply).
    @discardableResult
    func command(_ c: FollowAlongCommand, shown: FollowAlongState, revision: UInt64) -> Bool {
        let t = Self.clock()
        guard let effects = engine.perform(c, shown: shown, revision: revision, now: t) else { return false }
        now = t
        perform(effects)
        updateTicker()
        project()
        Perf.event("UX action accepted")
        return true
    }

    func start() { act { $0.start(now: $1) } }
    func pause() { act { $0.pause(now: $1) } }
    func resume() { act { $0.resume(now: $1) } }
    func skip() { act { $0.skip(now: $1) } }
    func next() { act { $0.next(now: $1) } }
    func end() { act { $0.end(now: $1) } }
    /// A call, the app leaving the front, an audio interruption, a TV coming or going.
    func interrupt() { act { $0.interrupt(now: $1) } }

    func extendRest() {
        let t = Self.clock()
        engine.extendRest(now: t)
        now = t
        project()
    }

    func setPace(_ p: FollowAlongPace) {
        let t = Self.clock()
        engine.setPace(p, now: t)
        now = t
        project()
    }

    /// The recorded exercise, in a continuous session: the rest keeps at least `seconds` while the camera has not yet
    /// confirmed the next video. Nothing is said.
    func holdRest(atLeast seconds: Double) {
        let t = Self.clock()
        engine.holdRest(atLeast: seconds, now: t)
        now = t
        project()
    }

    /// The recorded exercise's "Start now" by hand: the rest runs down from `seconds` at most.
    func shortenRest(to seconds: Double) {
        let t = Self.clock()
        engine.shortenRest(to: seconds, now: t)
        now = t
        project()
    }

    /// Seconds of rest left on the session's own clock, read now (nil outside a running rest).
    var restRemainingNow: Double? {
        guard case .resting = engine.state else { return nil }
        return engine.restRemaining(at: Self.clock())
    }

    /// Words the person may be too far away to read (the recorded exercise's setup advice, its practice): said if
    /// spoken cues are on, or given to VoiceOver — with the session's one voice, so two voices never overlap. Not a
    /// cue: the caption is left as it is.
    func announce(_ text: String) {
        guard !text.isEmpty else { return }
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: text)
        } else if spokenCues {
            voice.say(text)
        }
    }

    /// The screen is going away: stop everything this session started.
    func close() {
        if !engine.state.isFinal { act { $0.end(now: $1) } }
        ticker?.cancel()
        ticker = nil
        voice.stop()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        if open { UIApplication.shared.isIdleTimerDisabled = false }
        open = false
    }

    // MARK: running

    private func act(_ change: (inout FollowAlongEngine, TimeInterval) -> [FollowAlongEffect]) {
        let t = Self.clock()
        let effects = change(&engine, t)
        now = t
        perform(effects)
        updateTicker()
        project()
    }

    private func tick() {
        let t = Self.clock()
        let effects = engine.tick(now: t)
        now = t
        perform(effects)
        updateTicker()
        project()
    }

    /// The screens' projection from the state just set; published only if it changed.
    private func project() {
        screen.update(ExerciseStage.follow(engine, exercises: exercises, now: now, caption: caption, spokenCues: spokenCues))
    }

    private func updateTicker() {
        let needed: Bool
        switch engine.state {
        case .playing, .resting: needed = true
        default: needed = false
        }
        if needed, ticker == nil {
            ticker = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard !Task.isCancelled, let self else { return }
                    self.tick()
                }
            }
        } else if !needed, let t = ticker {
            t.cancel()
            ticker = nil
        }
        if engine.state.isFinal, open {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private func perform(_ effects: [FollowAlongEffect]) {
        for effect in effects {
            switch effect {
            case .stopSpeech:
                voice.stop()
            case .say(let cue):
                let text = Self.words(cue, exercises, continuous: engine.continuous, coaching: engine.coaching)
                guard !text.isEmpty else { continue }
                caption = text
                if UIAccessibility.isVoiceOverRunning {
                    UIAccessibility.post(notification: .announcement, argument: text)
                } else if spokenCues {
                    voice.say(text)
                }
            }
        }
    }

    // MARK: what is said (and shown)

    /// With `coaching`, the exercise's own words (ExerciseCoach): how the movement goes when it is introduced —
    /// with "Get ready", or, where a continuous session starts it without one, as it begins — and a reminder now and
    /// then while it runs.
    static func words(_ cue: FollowAlongCue, _ exercises: [Exercise], continuous: Bool = false, coaching: Bool = false) -> String {
        func name(_ i: Int) -> String { exercises.indices.contains(i) ? exercises[i].name.current : "" }
        func how(_ i: Int) -> String? { coaching && exercises.indices.contains(i) ? ExerciseCoach.how(exercises[i].id) : nil }
        switch cue {
        case .getReady(let i):
            let where_ = exercises.indices.contains(i) ? setupLine(exercises[i].position) : ""
            if let how = how(i) { return tr("%1$@. %2$@ %3$@ Tap Begin when you are ready.", name(i), where_, how) }
            return tr("%1$@. %2$@ Tap Begin when you are ready.", name(i), where_)
        case .begin(let i):
            // A continuous session starts every exercise after the first without a "Get ready": its words come here.
            if continuous, i > 0, let how = how(i) { return tr("%@ Follow the figure, slowly.", how) }
            return tr("Follow the figure, slowly and in a range that feels comfortable.")
        case .lastDemonstration:
            return tr("One more time.")
        case .coach(let i, let n):
            let tips = exercises.indices.contains(i) ? ExerciseCoach.tips(exercises[i].id) : []
            return tips.indices.contains(n) ? tips[n] : ""
        case .rest(let next):
            return continuous ? tr("Rest. Next: %@. It starts by itself.", name(next)) : tr("Rest. Next: %@.", name(next))
        case .startingSoon:
            return tr("Get ready.")
        case .finished:
            return tr("That is the end of the session.")
        }
    }

    /// How to be placed for an exercise (seated or standing).
    static func setupLine(_ position: ExercisePosition?) -> String {
        position == .standing
            ? tr("Stand next to something sturdy you can hold.")
            : tr("Sit tall on a stable chair without wheels, feet flat on the floor.")
    }
}
