// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// One hand's two-target tapping attempt, apart from the screen that runs it (TouchTestView), so its rules can be
// checked without iOS (Checks/linux/reliability_gates.swift) and so the protocol runtime's pilot can be compared with
// it event for event (ProtocolKit, screenTap). Plan R-05:
//
//   - Identity: each start is a new attempt with its own ID. Every callback that can arrive late — the spoken "Go",
//     the 30-second timer — carries the ID it was started for, and does nothing for any other attempt, a cancelled
//     one included. So "Start again", leaving the app or turning the phone cannot be followed by a stale Go or Stop.
//   - Clock: Go and the touches are on the same clock, seconds of system uptime (UITouch timestamps; ProcessInfo's
//     systemUptime). Go is the moment speech of "Go!" was reported to start — a proxy for when it was heard, labelled
//     so in the trace (goSource), not a measured acoustic onset. To be verified on devices.
//   - Window: locked at Go: a touch counts when it comes down within [Go, Go + 30 s] (TouchMeasures' boundary,
//     unchanged), by its own timestamp. A late timer never lengthens the window; a touch down after it, before the
//     timer, is not counted (lateTouches), and one after the timer belongs to no attempt. A touch down inside the
//     window that lifts after it counts, with its real lift time; one still down when the trace is committed does not
//     count (heldAtEnd).
//   - Geometry: the circles and the drawing area are frozen when the attempt starts. If the area changes while it
//     runs (the phone turned, the window resized), the touches no longer match the circles: the attempt is cancelled
//     and the hand starts again.
//   - Evidence: the raw touches and the result are saved together (TouchEvidence): the result is not saved as complete
//     when its touches could not be; the person can retry, or keep it marked as missing its raw touches.
// Foundation only.

import Foundation

struct TapAttempt: Equatable, Sendable {
    enum Status: String, Codable, Sendable {
        /// Started; "Ready… Go" is being spoken.
        case waitingForGo
        /// Go heard: touches count.
        case acquiring
        /// The window is over (by the timer): the hand is done; a lift of a touch that came down inside it is still taken.
        case complete
        /// Cancelled (start again, left the app, the screen changed, the test cancelled): never a result.
        case cancelled
    }

    /// What Go's time is.
    static let goSource = "speechStarted"
    /// The clock of Go and the touches.
    static let clock = "systemUptime"

    let id: UUID
    let hand: String
    let targets: [TouchTarget]
    let width: Double
    let height: Double
    let duration: Double
    private(set) var status: Status = .waitingForGo
    /// Go on the touch clock; nil until it is heard.
    private(set) var goTime: Double?
    /// Touches that came down in the window and lifted (times from Go).
    private(set) var taps: [TouchTap] = []
    /// Touches that came down after the window (not counted).
    private(set) var lateTouches = 0
    /// The touch down now, if any (its time on the touch clock, where it came down).
    private struct Held: Equatable, Sendable { var t: Double; var x: Double; var y: Double }
    private var down: Held?

    init(id: UUID = UUID(), hand: String, targets: [TouchTarget], width: Double, height: Double, duration: Double) {
        self.id = id
        self.hand = hand
        self.targets = targets
        self.width = width
        self.height = height
        self.duration = duration
    }

    /// Go + duration on the touch clock (nil before Go).
    var deadline: Double? { goTime.map { $0 + duration } }
    /// A touch is down that came down inside the window.
    var touchHeld: Bool { down != nil }

    /// Go was heard (the speech callback, carrying the attempt it was started for). False: stale or out of turn.
    @discardableResult
    mutating func go(attempt: UUID, at t: Double) -> Bool {
        guard attempt == id, status == .waitingForGo, t.isFinite else { return false }
        goTime = t
        status = .acquiring
        return true
    }

    /// A finger came down (UITouch timestamp). Before Go it is ignored; after the window, while the attempt is still
    /// acquiring (the timer not there yet), it is not counted but noted (lateTouches); once the timer has ended the
    /// attempt it belongs to no attempt.
    mutating func touchDown(x: Double, y: Double, at t: Double) {
        guard status == .acquiring, let go = goTime, let end = deadline, t.isFinite else { return }
        guard t >= go else { return }                                   // before Go (a timestamp earlier than the cue)
        guard t <= end else { lateTouches += 1; return }
        down = Held(t: t, x: x, y: y)
    }

    /// The finger lifted (or the touch was cancelled by the system).
    mutating func touchUp(at t: Double) {
        guard let d = down, let go = goTime, status == .acquiring || status == .complete else { return }
        down = nil
        taps.append(TouchTap(down: d.t - go, up: max(t, d.t) - go, x: d.x, y: d.y))
    }

    /// The timer of the attempt it was started for. Ends the window, which stays where Go put it whatever the time now.
    /// False: stale, before Go, or already over.
    @discardableResult
    mutating func deadlineReached(attempt: UUID) -> Bool {
        guard attempt == id, status == .acquiring else { return false }
        status = .complete
        return true
    }

    mutating func cancel() {
        guard status != .complete else { return }
        status = .cancelled
        down = nil
    }

    /// The hand's trial for the trace: only a complete attempt; a touch still down does not count (heldAtEnd).
    var trial: TapTrial? {
        guard status == .complete else { return nil }
        return TapTrial(targets: targets, events: taps, duration: duration, width: width, height: height,
                        attemptID: id, goSource: Self.goSource, clock: Self.clock,
                        lateTouches: lateTouches, heldAtEnd: touchHeld ? 1 : 0)
    }
}

/// Saving a touchscreen test: the raw touches first, then the result, so a result is never saved as complete without
/// them. If the touches cannot be saved, nothing is saved and the error comes back (the screen offers Try again);
/// `withoutTrace` (the person chose to keep the result anyway) saves the result marked as missing its raw touches.
enum TouchEvidence {
    static func commit(_ record: CheckRecord, trace: TouchTrace, withoutTrace: Bool,
                       saveTrace: (TouchTrace, UUID) throws -> Void, saveRecord: (CheckRecord) -> Void) -> Error? {
        var r = record
        if withoutTrace {
            r.touch?.traceMissing = true
            saveRecord(r)
            return nil
        }
        do { try saveTrace(trace, record.id) } catch { return error }
        r.touch?.traceMissing = nil
        saveRecord(r)
        return nil
    }
}

/// One tapping test's hands as TouchTestView runs them: the attempt under way, the hands whose window is over (a touch
/// that came down before Stop may still lift), which attempt the finger now down belongs to, and the shadow protocol
/// if a developer turned it on (ScreenTapPilot.swift). The view keeps it in @State and only calls these, so
/// Checks/linux/protocol_main.swift drives exactly the logic the screen uses.
struct TapSession {
    private(set) var attempt: TapAttempt?
    private(set) var finished: [String: TapAttempt] = [:]
    private(set) var touchOwner: UUID?
    var shadow: ScreenTapShadow?

    /// An attempt waiting for Go or under way.
    var running: Bool { attempt.map { $0.status == .waitingForGo || $0.status == .acquiring } ?? false }

    /// Start the test: a new attempt with the circles and area frozen now. Its ID guards every late callback.
    mutating func start(hand: String, targets: [TouchTarget], width: Double, height: Double, duration: Double) -> UUID {
        let a = TapAttempt(hand: hand, targets: targets, width: width, height: height, duration: duration)
        attempt = a
        shadow?.attemptStarted(hand: hand, attemptID: a.id)
        return a.id
    }

    /// Go heard for attempt `id` at `t` (touch clock). False: stale or out of turn.
    mutating func go(_ id: UUID, at t: Double) -> Bool {
        guard attempt?.go(attempt: id, at: t) == true else { return false }
        shadow?.go(at: t)
        return true
    }

    /// The timer of attempt `id`: its window is over and the hand is finished (kept for a lift after Stop).
    mutating func deadline(_ id: UUID) -> Bool {
        guard attempt?.deadlineReached(attempt: id) == true, let a = attempt else { return false }
        shadow?.deadline(hand: a.hand)
        finished[a.hand] = a
        attempt = nil
        return true
    }

    mutating func touchDown(x: Double, y: Double, at t: Double) {
        guard attempt != nil else { return }
        attempt?.touchDown(x: x, y: y, at: t)
        touchOwner = attempt?.touchHeld == true ? attempt?.id : nil
        shadow?.touchDown(x: x, y: y, at: t)
    }

    /// A lift goes to the attempt the finger came down in: the current one, or a hand whose window ended meanwhile.
    mutating func touchUp(at t: Double) {
        shadow?.touchUp(at: t)
        guard let owner = touchOwner else { return }
        touchOwner = nil
        if attempt?.id == owner { attempt?.touchUp(at: t) }
        else if let hand = finished.first(where: { $0.value.id == owner })?.key { finished[hand]?.touchUp(at: t) }
    }

    /// The attempt under way is cancelled (`interruption`: why, when it was not the person's stop); its pending Go and
    /// timer then do nothing.
    mutating func cancel(interruption: String? = nil) {
        if running {
            attempt?.cancel()
            shadow?.cancelled(interruption: interruption != nil, reason: interruption ?? "start again")
        }
        attempt = nil
        if let owner = touchOwner, !finished.values.contains(where: { $0.id == owner }) { touchOwner = nil }
    }

    /// The finished hands' trials, for the trace.
    var trials: [String: TapTrial] { finished.compactMapValues(\.trial) }

    /// At the save: the shadow compares each finished hand and commits; its divergences (empty without a shadow).
    func saved(trace: Data) -> [String] {
        guard let shadow else { return [] }
        for a in finished.values.sorted(by: { $0.hand > $1.hand }) { shadow.compare(a) }
        shadow.saved(trace: trace)
        return shadow.divergences
    }
}
