// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Small pure parts of the recorded exercise (UX roadmap 3.4, 3.5), Foundation only and checked on Linux
// (Checks/linux/recorder_main.swift):
// - FreshSampleWatchdog: the camera stopped delivering frames at all (not "nobody in view", which still has frames).
//   The session pauses a moving exercise after a grace interval and says so; it never resumes by itself. This is not a
//   fall detector and is never described as one.
// - SetupAdviceHold: the setup screen's one correction stays put — a new one replaces it only when it is more serious,
//   or when the shown one has been gone a moment — and "good" shows only after good samples held. The setup's own
//   start gate is not changed by this: it is only what is shown.
// - HandControlPreferences: the hand and the hold time the person chose (within InteractionProfile's bounds; default
//   either hand, 1.2 s), and whether the practice was done. Kept in UserDefaults, apart from any health data; the
//   session record keeps the profile actually used.

import Foundation

struct FreshSampleWatchdog: Equatable, Sendable {
    /// Seconds without any frame before the camera counts as stalled (camera frames arrive many times a second).
    let grace: Double
    private(set) var last: Double
    private(set) var stalled = false

    /// `start`: when the camera was started (the clock the frames' times are on).
    init(grace: Double = 3.0, start: Double) {
        self.grace = grace
        last = start
    }

    enum Change: Equatable, Sendable { case stalled, recovered }

    /// A frame arrived, acquired at `t`. Returns .recovered when new frames come back after a stall; a late frame from
    /// before the last one changes nothing.
    mutating func sample(at t: Double) -> Change? {
        guard t > last else { return nil }
        last = t
        guard stalled else { return nil }
        stalled = false
        return .recovered
    }

    /// The session's own clock tick. Returns .stalled once, when no frame has come for `grace`.
    mutating func check(now: Double) -> Change? {
        guard !stalled, now - last > grace else { return nil }
        stalled = true
        return .stalled
    }
}

struct SetupAdviceHold: Equatable, Sendable {
    /// Seconds a shown correction stays after it stopped being reported.
    let clearAfter: Double
    /// Seconds with no correction before "good" is shown.
    let goodAfter: Double
    /// The correction shown (an issue kind), and since when the setup has had none.
    private(set) var shown: Int?
    private var shownSeverity = 0
    private var shownLastSeen = 0.0
    private var clearSince: Double?

    init(clearAfter: Double = 1.5, goodAfter: Double = 1.0) {
        self.clearAfter = clearAfter
        self.goodAfter = goodAfter
    }

    enum Advice: Equatable, Sendable {
        /// No frame yet, or no recent one.
        case waiting
        case correction(Int)
        case good
        /// Between a correction and "good": nothing new is shown yet.
        case settling
    }

    /// `issues`: the setup's corrections now, most important first (kind, severity). `fresh`: a recent frame exists.
    mutating func update(issues: [(kind: Int, severity: Int)], fresh: Bool, now: Double) -> Advice {
        guard fresh else {
            shown = nil
            clearSince = nil
            return .waiting
        }
        if let s = shown, issues.contains(where: { $0.kind == s }) { shownLastSeen = now }
        if let top = issues.first {
            clearSince = nil
            if shown == nil || top.severity > shownSeverity || now - shownLastSeen >= clearAfter {
                if shown != top.kind {
                    shown = top.kind
                    shownSeverity = top.severity
                    shownLastSeen = now
                }
            }
            return .correction(shown ?? top.kind)
        }
        if clearSince == nil { clearSince = now }
        if let s = shown, now - shownLastSeen < clearAfter { return .correction(s) }
        shown = nil
        return now - (clearSince ?? now) >= goodAfter ? .good : .settling
    }
}

enum HandControlPreferences {
    static let handKey = "exercise.handControl.hand"
    static let dwellKey = "exercise.handControl.dwell"
    static let practiceDoneKey = "exercise.handControl.practiceDone"
    /// The hold times offered (seconds), all inside InteractionProfile's 0.5 … 3.
    static let dwellChoices: [Double] = [1.0, 1.2, 1.5, 2.0]

    /// The profile to use: the defaults, with the person's hand and hold time if they chose them.
    static func profile(_ defaults: UserDefaults = .standard) -> InteractionProfile {
        var p = InteractionProfile()
        if let raw = defaults.string(forKey: handKey), let hand = InteractionHand(rawValue: raw) { p.hand = hand }
        let dwell = defaults.double(forKey: dwellKey)
        if dwellChoices.contains(dwell) { p.dwell = dwell }
        return p
    }

    static func practiceDone(_ defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: practiceDoneKey) }
    static func setPracticeDone(_ done: Bool, _ defaults: UserDefaults = .standard) { defaults.set(done, forKey: practiceDoneKey) }
}

/// When a setup correction is said aloud (the recorded exercise and the tests on your own). The screen keeps showing
/// it; the voice should help, not nag:
/// - anything new waits `gap` seconds after the last thing said;
/// - the same correction again only after `repeatAfter` seconds, and `maxTimes` times in all;
/// - one that is only worth fixing (a slight tilt, off to the side, a bit far: severity 1) is said once.
struct SetupAdviceSpeech: Equatable, Sendable {
    var gap = 4.0
    var repeatAfter = 12.0
    var maxTimes = 3
    private var lastText: String?
    private var lastAt = -Double.infinity
    private var times: [String: Int] = [:]

    init(gap: Double = 4.0, repeatAfter: Double = 12.0, maxTimes: Int = 3) {
        self.gap = gap
        self.repeatAfter = repeatAfter
        self.maxTimes = maxTimes
    }

    /// Whether to say `text` now; counts it when so.
    mutating func shouldSay(_ text: String, minor: Bool, now: Double) -> Bool {
        let said = times[text, default: 0]
        guard said < (minor ? 1 : maxTimes), now - lastAt >= gap else { return false }
        if text == lastText, now - lastAt < repeatAfter { return false }
        times[text] = said + 1
        lastText = text
        lastAt = now
        return true
    }

    /// Something else was said (the "good" line): the next correction waits as after any speech.
    mutating func spoke(at now: Double) {
        lastAt = now
        lastText = nil
    }

    /// A new place to get into (the next station): every correction may be said again.
    mutating func reset() {
        times = [:]
        lastText = nil
        lastAt = -.infinity
    }
}
