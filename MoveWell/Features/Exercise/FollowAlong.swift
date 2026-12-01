// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Follow Along: a guided sequence of exercise demonstrations (this timeline knows no camera; the optional live picture
// beside the figure is Features/ExerciseMirror, and filming is the separate recorded exercise). This file is the session's one timeline
// and state machine, kept free of UIKit and audio so it can be checked anywhere (Checks/linux/exercise_main.swift):
//
//   idle → preparing → playing → resting / paused → … → completed / canceled
//
// - One clock. The session's time (a monotonic clock read by the caller) decides where the figure is, when the
//   spoken cues come, when a rest ends; the web view and the voice follow it (FollowAlongSession).
// - The animation's loops are demonstrations, not the person's repetitions. Nothing here counts or claims a
//   repetition; a played demonstration is only "the animation played".
// - Transitions into movement are the person's: every exercise waits in "Get ready" until Start. A rest ends in
//   "Get ready" for the next exercise, never in movement. Pause, Skip, Next and End work at any time.
// - A continuous session (`continuous`, the person's choice in the setup, for several exercises in a row) is the one
//   exception: the first exercise still waits for Start; after it, each exercise is followed by a rest of at least
//   `FollowAlong.minLead` seconds — its countdown on the screen, "get ready" said near its end — and the next exercise
//   then starts by itself. Pause, +30 s, Skip and End work as ever, and nothing resumes by itself after a pause.
// - Nothing is marked done here. The summary shows what played; the person marks what they did (ExerciseNotes).

import Foundation

/// How fast the demonstrations play.
enum FollowAlongPace: String, Codable, CaseIterable, Identifiable, Sendable {
    case slower, normal

    var id: String { rawValue }

    /// The animation's playback rate (1: as motions.json times it).
    var rate: Double { self == .slower ? 0.7 : 1 }
}

/// One exercise of a session, resolved against the library.
struct FollowAlongItem: Equatable, Sendable {
    var exerciseID: String
    /// One demonstration at rate 1 (motions.json `duration_s`).
    var cycleSeconds: Double
    /// Demonstrations to play: the animation's loops, not the person's repetitions.
    var cycles: Int
    /// Rest after this exercise (ignored after the last one).
    var restSeconds: Int

    init(exerciseID: String, cycleSeconds: Double, cycles: Int, restSeconds: Int = 0) {
        self.exerciseID = exerciseID
        self.cycleSeconds = max(0.2, cycleSeconds)
        self.cycles = min(FollowAlong.maxCycles, max(1, cycles))
        self.restSeconds = min(FollowAlong.maxRestSeconds, max(0, restSeconds))
    }

    /// Seconds the demonstrations take at a pace.
    func playSeconds(_ pace: FollowAlongPace) -> Double { Double(cycles) * cycleSeconds / pace.rate }
}

enum FollowAlong {
    /// Spoken cues on or off (the person's choice, kept between sessions).
    static let spokenKey = "exercise.followAlong.spoken"
    /// Before the person chooses: as the tests' "Spoken instructions" setting (VoiceGuide.enabledKey).
    static var spokenDefault: Bool { UserDefaults.standard.object(forKey: "voiceGuidance") as? Bool ?? true }

    static let maxCycles = 20
    static let maxRestSeconds = 600
    static let restStep = 15
    static let extraRest = 30
    /// A continuous session: the shortest pause before the next exercise starts by itself, also when the routine has no
    /// rest — time to see what comes next and to take its start position.
    static let minLead = 5
    /// …and how long before the start "get ready" is said.
    static let leadCue = 3.0
    /// Several exercises in a row play as a continuous session unless the person turns it off (kept between sessions).
    static let continuousKey = "exercise.followAlong.continuous"
    /// The coach's reminders while an exercise runs (ExerciseCoach): how many there are for an exercise, and the
    /// least time between one and whatever was said before it, so the coach never talks over a cue or without pause.
    static let coachTips = 3
    static let coachGap = 9.0
    static var continuousDefault: Bool { UserDefaults.standard.object(forKey: continuousKey) as? Bool ?? true }

    /// What a session will take: demonstrations and rests apart (no rest after the last exercise).
    static func estimate(_ items: [FollowAlongItem], pace: FollowAlongPace) -> (movement: Double, rest: Double) {
        let movement = items.reduce(0) { $0 + $1.playSeconds(pace) }
        let rest = items.dropLast().reduce(0) { $0 + Double($1.restSeconds) }
        return (movement, rest)
    }
}

enum FollowAlongState: Equatable, Sendable {
    /// Set up: pace and spoken cues are chosen; nothing plays.
    case idle
    /// "Get ready" for exercise i: the figure stands at the start; waits for Start.
    case preparing(Int)
    /// Exercise i's demonstrations are playing.
    case playing(Int)
    /// Rest after exercise i; the next exercise is shown, still.
    case resting(Int)
    /// Paused while exercise i played, or during the rest after it.
    case paused(Int, resting: Bool)
    case completed
    case canceled

    var isFinal: Bool { self == .completed || self == .canceled }
}

/// What a session's voice says (FollowAlongSession puts it into words). Every cue is also on the screen as text.
enum FollowAlongCue: Equatable, Sendable {
    /// The exercise's name, seated or standing, and "tap Start when you are ready".
    case getReady(Int)
    /// Movement begins.
    case begin(Int)
    /// The last demonstration of the exercise has started.
    case lastDemonstration(Int)
    /// A coach's reminder for the exercise under way (the exercise, and which of its reminders, from 0).
    case coach(Int, Int)
    /// Rest; names the next exercise.
    case rest(next: Int)
    /// A continuous session: the rest is nearly over, the next exercise is about to start by itself.
    case startingSoon(Int)
    case finished
}

enum FollowAlongEffect: Equatable, Sendable {
    case say(FollowAlongCue)
    /// Anything still being said is out of date: stop it.
    case stopSpeech
}

/// What happened to one exercise of the session, for the summary. Only the animation is described: whether the
/// person moved is theirs to say.
struct FollowAlongOutcome: Equatable, Sendable {
    /// The demonstrations began: Start was tapped, or — in a continuous session — the rest before it ran out.
    var started = false
    /// Demonstrations played to their end.
    var demonstrationsPlayed = 0
    /// Every demonstration played.
    var finished = false
    var skipped = false
    /// Seconds the animation played (wall clock, pauses excluded).
    var playedSeconds = 0.0
}

/// Where the figure should be: the exercise, playing or still, at which rate, and its time into the
/// demonstration at a moment of the session's clock. It changes only at transitions and at each new demonstration,
/// so the web view is set again (resynchronised) once per loop and otherwise left to play.
struct FollowAlongFigure: Equatable, Sendable {
    var exerciseID: String
    var playing: Bool
    var rate: Double
    /// Seconds into the demonstration at `since`.
    var position: Double
    var since: TimeInterval
    var cycleSeconds: Double

    /// Seconds into the demonstration at `now` (the same clock as `since`).
    func position(at now: TimeInterval) -> Double {
        let p = playing ? position + max(0, now - since) * rate : position
        guard cycleSeconds > 0 else { return 0 }
        return p.truncatingRemainder(dividingBy: cycleSeconds)
    }
}

struct FollowAlongEngine: Sendable {
    let items: [FollowAlongItem]
    private(set) var state: FollowAlongState = .idle {
        didSet { if state != oldValue { stateRevision &+= 1 } }
    }
    /// Counts the changes of `state`. A screen's button carries the revision it was shown with (perform(_:shown:
    /// revision:now:)), so a press from an earlier visit to the same state — paused, resumed, paused again — does nothing.
    private(set) var stateRevision: UInt64 = 0
    private(set) var pace: FollowAlongPace
    /// The person chose a continuous session: after each exercise but the last, a rest of at least
    /// `FollowAlong.minLead` seconds, then the next exercise starts by itself.
    let continuous: Bool
    private(set) var outcomes: [FollowAlongOutcome]
    /// Seconds the animation played in all (wall clock, pauses and rests excluded).
    private(set) var playingSeconds = 0.0

    // playing: time into the current exercise's demonstrations = startPosition + (now − spanStart) × rate
    private var spanStart: TimeInterval = 0
    private var startPosition = 0.0
    private var announcedLast = false
    /// Coaching: the reminders said in the exercise under way, the demonstration the last one was said in, and when
    /// anything was last said in it.
    let coaching: Bool
    private var coachSaid = 0
    private var coachDemonstration = 0
    private var lastSaid: TimeInterval = 0
    // resting
    private var restEnds: TimeInterval = 0
    private var restLeft = 0.0
    private var announcedLead = false
    // paused while playing
    private var pausedPosition = 0.0

    init(items: [FollowAlongItem], pace: FollowAlongPace = .normal, continuous: Bool = false, coaching: Bool = false) {
        self.items = items
        self.pace = pace
        self.continuous = continuous
        self.coaching = coaching
        outcomes = Array(repeating: FollowAlongOutcome(), count: items.count)
    }

    // MARK: reading

    /// The exercise on screen (during a rest: the one just played).
    var index: Int? {
        switch state {
        case .preparing(let i), .playing(let i), .resting(let i), .paused(let i, _): return i
        default: return nil
        }
    }

    /// The exercise the figure shows: during a rest, the next one.
    var shownIndex: Int? {
        switch state {
        case .resting(let i), .paused(let i, resting: true): return min(i + 1, items.count - 1)
        default: return index
        }
    }

    /// Seconds into the current exercise's demonstrations.
    func position(at now: TimeInterval) -> Double {
        switch state {
        case .playing: return startPosition + max(0, now - spanStart) * pace.rate
        case .paused(_, resting: false): return pausedPosition
        default: return 0
        }
    }

    /// The demonstration under way, from 1 (for "Demonstration 2 of 3").
    func demonstration(at now: TimeInterval) -> Int? {
        guard let i = index, case .playing = state.pausedOrPlaying else { return nil }
        let item = items[i]
        return min(item.cycles, Int(position(at: now) / item.cycleSeconds) + 1)
    }

    /// Seconds of rest left.
    func restRemaining(at now: TimeInterval) -> Double? {
        switch state {
        case .resting: return max(0, restEnds - now)
        case .paused(_, resting: true): return restLeft
        default: return nil
        }
    }

    /// Where the figure should be (nil: no figure, before the start and after the end).
    func figure(at now: TimeInterval) -> FollowAlongFigure? {
        guard let shown = shownIndex else { return nil }
        let item = items[shown]
        func still(_ position: Double) -> FollowAlongFigure {
            FollowAlongFigure(exerciseID: item.exerciseID, playing: false, rate: pace.rate, position: position,
                              since: 0, cycleSeconds: item.cycleSeconds)
        }
        switch state {
        case .playing:
            // Anchored at the start of the demonstration under way (or at the span's start, if later).
            let p = position(at: now)
            let loop = min(Double(item.cycles - 1), (p / item.cycleSeconds).rounded(.down))
            let loopStart = loop * item.cycleSeconds
            if loopStart <= startPosition {
                return FollowAlongFigure(exerciseID: item.exerciseID, playing: true, rate: pace.rate,
                                         position: startPosition - loopStart, since: spanStart,
                                         cycleSeconds: item.cycleSeconds)
            }
            return FollowAlongFigure(exerciseID: item.exerciseID, playing: true, rate: pace.rate, position: 0,
                                     since: spanStart + (loopStart - startPosition) / pace.rate,
                                     cycleSeconds: item.cycleSeconds)
        case .paused(_, resting: false):
            return still(pausedPosition.truncatingRemainder(dividingBy: item.cycleSeconds))
        default:
            return still(0)
        }
    }

    /// The session's summary (also when ended early).
    var endedEarly: Bool { state == .canceled }

    // MARK: the person's actions

    /// Setup done: "Get ready" for the first exercise.
    mutating func begin(now: TimeInterval) -> [FollowAlongEffect] {
        guard state == .idle else { return [] }
        guard !items.isEmpty else { state = .completed; return [] }
        state = .preparing(0)
        return [.stopSpeech, .say(.getReady(0))]
    }

    /// Start the exercise that is ready.
    mutating func start(now: TimeInterval) -> [FollowAlongEffect] {
        guard case .preparing(let i) = state else { return [] }
        return play(i, now: now)
    }

    mutating func pause(now: TimeInterval) -> [FollowAlongEffect] {
        switch state {
        case .playing(let i):
            closeSpan(i, now: now)
            pausedPosition = startPosition
            state = .paused(i, resting: false)
            return [.stopSpeech]
        case .resting(let i):
            restLeft = max(0, restEnds - now)
            state = .paused(i, resting: true)
            return [.stopSpeech]
        default:
            return []
        }
    }

    /// Something took the person's attention or the screen (a call, the app left, the TV went): pause, and silence
    /// what was being said. Nothing restarts by itself.
    mutating func interrupt(now: TimeInterval) -> [FollowAlongEffect] {
        switch state {
        case .playing, .resting: return pause(now: now)
        case .preparing: return [.stopSpeech]
        default: return []
        }
    }

    mutating func resume(now: TimeInterval) -> [FollowAlongEffect] {
        guard case .paused(let i, let resting) = state else { return [] }
        if resting {
            state = .resting(i)
            restEnds = now + restLeft
        } else {
            state = .playing(i)
            spanStart = now
            startPosition = pausedPosition
        }
        return []
    }

    /// Leave the current exercise (or the rest) for the next one's "Get ready" (a continuous session: for the short
    /// rest before the next one, or — from a rest — for the next exercise itself).
    mutating func skip(now: TimeInterval) -> [FollowAlongEffect] {
        switch state {
        case .preparing(let i), .playing(let i), .paused(let i, resting: false):
            if case .playing = state { closeSpan(i, now: now) }
            if !outcomes[i].finished { outcomes[i].skipped = true }
            return leave(i, now: now)
        case .resting(let i), .paused(let i, resting: true):
            return endRest(after: i, now: now)
        default:
            return []
        }
    }

    /// The rest's Next: on to the next exercise's "Get ready" now (a continuous session's "Start now": the next
    /// exercise itself).
    mutating func next(now: TimeInterval) -> [FollowAlongEffect] {
        switch state {
        case .resting(let i), .paused(let i, resting: true): return endRest(after: i, now: now)
        default: return []
        }
    }

    /// More rest (the rest's "+30 s").
    mutating func extendRest(by seconds: Int = FollowAlong.extraRest, now: TimeInterval) {
        let cap = Double(FollowAlong.maxRestSeconds)
        switch state {
        case .resting:
            restEnds = min(restEnds + Double(seconds), now + cap)
            if restEnds - now > FollowAlong.leadCue { announcedLead = false }
        case .paused(_, resting: true): restLeft = min(restLeft + Double(seconds), cap)
        default: break
        }
    }

    /// A running rest keeps at least `seconds` (the recorded exercise: the camera has not confirmed the next video
    /// yet). Not a choice of the person's and never said.
    mutating func holdRest(atLeast seconds: Double, now: TimeInterval) {
        guard case .resting = state else { return }
        restEnds = max(restEnds, now + max(0, seconds))
    }

    /// A running rest keeps at most `seconds` (the recorded exercise's "Start now" by hand: the short countdown, then
    /// the next exercise).
    mutating func shortenRest(to seconds: Double, now: TimeInterval) {
        guard case .resting = state else { return }
        restEnds = min(restEnds, now + max(0, seconds))
    }

    /// Slower or normal, at any time; the figure keeps its place.
    mutating func setPace(_ p: FollowAlongPace, now: TimeInterval) {
        guard p != pace else { return }
        if case .playing(let i) = state { closeSpan(i, now: now) }
        pace = p
    }

    /// End the session now (what played stays in the summary).
    mutating func end(now: TimeInterval) -> [FollowAlongEffect] {
        guard !state.isFinal else { return [] }
        if case .playing(let i) = state { closeSpan(i, now: now) }
        state = .canceled
        return [.stopSpeech]
    }

    // MARK: the clock

    /// Called a few times a second while playing or resting.
    mutating func tick(now: TimeInterval) -> [FollowAlongEffect] {
        switch state {
        case .playing(let i):
            let item = items[i]
            let p = position(at: now)
            outcomes[i].demonstrationsPlayed = min(item.cycles, Int(p / item.cycleSeconds))
            if p >= Double(item.cycles) * item.cycleSeconds { return finishItem(i, now: now) }
            if !announcedLast, p >= Double(item.cycles - 1) * item.cycleSeconds {
                announcedLast = true
                lastSaid = now
                return [.say(.lastDemonstration(i))]
            }
            // The coach: one reminder near the start of a demonstration — not the first (the exercise has just been
            // introduced) and not the last (it has its own cue) — and only after a pause since the last thing said.
            if coaching, coachSaid < FollowAlong.coachTips {
                let k = Int(p / item.cycleSeconds)
                let into = p - Double(k) * item.cycleSeconds
                if k >= 1, k < item.cycles - 1, k > coachDemonstration, into <= 0.4 * item.cycleSeconds, now - lastSaid >= FollowAlong.coachGap {
                    coachDemonstration = k
                    coachSaid += 1
                    lastSaid = now
                    return [.say(.coach(i, coachSaid - 1))]
                }
            }
            return []
        case .resting(let i):
            if now >= restEnds { return endRest(after: i, now: now) }
            if continuous, !announcedLead, restEnds - now <= FollowAlong.leadCue {
                announcedLead = true
                return [.say(.startingSoon(i + 1))]
            }
            return []
        default:
            return []
        }
    }

    // MARK: private

    /// The animation stops playing at `now`: count the time, keep its place.
    private mutating func closeSpan(_ i: Int, now: TimeInterval) {
        let dt = max(0, now - spanStart)
        startPosition += dt * pace.rate
        spanStart = now
        playingSeconds += dt
        outcomes[i].playedSeconds += dt
        let item = items[i]
        outcomes[i].demonstrationsPlayed = min(item.cycles, Int(startPosition / item.cycleSeconds))
    }

    private mutating func finishItem(_ i: Int, now: TimeInterval) -> [FollowAlongEffect] {
        // Count the play time up to the exact end of the last demonstration, not the tick that noticed it.
        let item = items[i]
        let end = spanStart + (Double(item.cycles) * item.cycleSeconds - startPosition) / pace.rate
        closeSpan(i, now: min(now, end))
        outcomes[i].demonstrationsPlayed = item.cycles
        outcomes[i].finished = true
        if i == items.count - 1 {
            state = .completed
            return [.stopSpeech, .say(.finished)]
        }
        if continuous || item.restSeconds > 0 {
            return rest(after: i, seconds: continuous ? max(item.restSeconds, FollowAlong.minLead) : item.restSeconds, now: now)
        }
        state = .preparing(i + 1)
        return [.stopSpeech, .say(.getReady(i + 1))]
    }

    /// The demonstrations of exercise i begin: from the person's Start, or — in a continuous session only — when the
    /// rest before it ends (endRest). Resume is the only other way into movement.
    private mutating func play(_ i: Int, now: TimeInterval) -> [FollowAlongEffect] {
        state = .playing(i)
        spanStart = now
        startPosition = 0
        announcedLast = items[i].cycles == 1
        coachSaid = 0
        coachDemonstration = 0
        lastSaid = now
        outcomes[i].started = true
        return [.stopSpeech, .say(.begin(i))]
    }

    private mutating func rest(after i: Int, seconds: Int, now: TimeInterval) -> [FollowAlongEffect] {
        state = .resting(i)
        restEnds = now + Double(seconds)
        announcedLead = false
        return [.stopSpeech, .say(.rest(next: i + 1))]
    }

    /// The exercise was left before its end (Skip): the next one's "Get ready" — in a continuous session the short
    /// rest before it.
    private mutating func leave(_ i: Int, now: TimeInterval) -> [FollowAlongEffect] {
        if i >= items.count - 1 {
            state = .completed
            return [.stopSpeech, .say(.finished)]
        }
        if continuous { return rest(after: i, seconds: FollowAlong.minLead, now: now) }
        state = .preparing(i + 1)
        return [.stopSpeech, .say(.getReady(i + 1))]
    }

    /// The rest after exercise i is over (it ran out, Next, or Skip): "Get ready" for the next exercise, which waits
    /// for Start — or, in a continuous session, the next exercise itself.
    private mutating func endRest(after i: Int, now: TimeInterval) -> [FollowAlongEffect] {
        if i >= items.count - 1 {
            state = .completed
            return [.stopSpeech, .say(.finished)]
        }
        if continuous { return play(i + 1, now: now) }
        state = .preparing(i + 1)
        return [.stopSpeech, .say(.getReady(i + 1))]
    }
}

/// What a button (on the phone, the phone as a remote, or later the TV by pose) asks the session to do.
enum FollowAlongCommand: String, Sendable, CaseIterable {
    case start, pause, resume, skip, next, extendRest, end
}

extension FollowAlongEngine {
    /// A command, pressed on a button shown for `shown`. Nil when it does not apply.
    ///
    /// - Pause and End apply in any state but the end: an out-of-date screen must never stand in the way of stopping.
    /// - The others apply only while the session is still in the state the button was shown for, so the second tap of
    ///   a double tap, or a press that arrives after a transition (a rest that just ended, a TV that just took over),
    ///   does nothing: Skip twice never skips two exercises, and Next twice never starts the next one.
    /// The same, for a button that also carries the state revision it was shown with (ExerciseStagePresentation): a
    /// press from an earlier visit to the same state is ignored. Pause and End are never blocked by an old screen.
    mutating func perform(_ command: FollowAlongCommand, shown: FollowAlongState, revision: UInt64,
                          now: TimeInterval) -> [FollowAlongEffect]? {
        switch command {
        case .pause, .end: break
        default: guard revision == stateRevision else { return nil }
        }
        return perform(command, shown: shown, now: now)
    }

    mutating func perform(_ command: FollowAlongCommand, shown: FollowAlongState, now: TimeInterval) -> [FollowAlongEffect]? {
        switch command {
        case .pause:
            switch state {
            case .playing, .resting: return pause(now: now)
            default: return nil
            }
        case .end:
            return state.isFinal ? nil : end(now: now)
        default:
            break
        }
        guard state == shown else { return nil }
        switch command {
        case .start:
            guard case .preparing = state else { return nil }
            return start(now: now)
        case .resume:
            guard case .paused = state else { return nil }
            return resume(now: now)
        case .skip:
            switch state {
            case .preparing, .playing, .paused, .resting: return skip(now: now)
            default: return nil
            }
        case .next:
            switch state {
            case .resting, .paused(_, resting: true): return next(now: now)
            default: return nil
            }
        case .extendRest:
            switch state {
            case .resting, .paused(_, resting: true):
                extendRest(now: now)
                return []
            default: return nil
            }
        case .pause, .end:
            return nil
        }
    }
}

private extension FollowAlongState {
    /// `.playing` while playing or paused mid-exercise (for the demonstration number).
    var pausedOrPlaying: FollowAlongState {
        switch self {
        case .playing(let i), .paused(let i, resting: false): return .playing(i)
        default: return self
        }
    }
}
