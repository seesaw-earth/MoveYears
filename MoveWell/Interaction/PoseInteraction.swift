// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Choosing on the TV with the body: the default control of the pose-controlled exercise (Pose Control and 3D
// Exercise plan §5–6). Foundation only, no camera, no UI: one live pose sample in (with its acquisition time), at most
// one command out, so that every rule can be checked on synthetic movements (Checks/linux/interaction_main.swift).
//
// Two-zone selection. A screen offers at most two choices, on the left and on the right of the TV. Raise the chosen
// hand a little (to the chest is enough), move it towards a choice, hold it there, then lower it. The zones are
// measured on the person's own body (from the hand's shoulder, in torso lengths), so they are the same near or far,
// seated or standing, and on the screen's left or right as the TV shows it (mirrored or not): the person reaches
// towards what they see, whichever hand they use.
//
//   disarmed ─ window opens → waitRelease ─ hand down for `release` → idle ─ hand up for `activation` → engaged
//   engaged ─ in a zone with a choice → hovering (the dwell fills) ─ `dwell` of valid, still samples → a command
//   → waitRelease …   Ambiguous or lost person → frozen ─ the same person for `reacquire` → waitRelease.
//
// The rules that keep a movement from becoming a command:
// - Navigation windows. A closed window (the exercise is under way) turns nothing into a command, however the arms
//   move; reopening it, and every new screen shown with a hand up, wants the hand lowered first.
// - The dwell counts acquisition time between fresh, valid samples only: a sample no newer than the last is dropped,
//   a gap longer than `maxGap` (a stalled camera, a dropped frame run) clears the dwell, a sample without the hand or
//   without the person clears it, and a hand moving faster than `stability` adds nothing (the dwell waits). It never
//   counts the time of a gap, nor frames drawn, nor callbacks.
// - One command per hold: after a command the hand must come down for `release` before the next.
// - Lowered means seen below the lowered line. When only the upper body is in the picture (a seated person at a table),
//   a lowered hand leaves the picture or goes under the table, so there — and only there (`unseenLowered`) — a hand
//   that has not been seen for a moment, while the shoulders are still seen, counts as lowered too. Without this the
//   person would wait for a hand the camera cannot see.
// - One person: when the tracker is not sure it follows the same person (someone else in view, the person lost),
//   control freezes and comes back only after the same person has been followed for `reacquire`. Never another
//   person's hand.
// - Each command carries the window's epoch and the screen's revision; the session accepts it only through an
//   InteractionGate presented with the same ones (a command from an earlier screen is refused).
//
// The values are first engineering choices, to be tuned with real users (VALIDATION.md); none is a validated
// accessibility threshold. This is a 2D control mapping, not a measurement: it never feeds a result.

import Foundation

/// A point of the camera's upright picture in picture-height units: x across (0 … width / height), y down (0 … 1).
struct InteractionPoint: Equatable, Sendable {
    var x: Double
    var y: Double

    static func - (a: Self, b: Self) -> Self { Self(x: a.x - b.x, y: a.y - b.y) }
    static func + (a: Self, b: Self) -> Self { Self(x: a.x + b.x, y: a.y + b.y) }
    static func * (a: Self, k: Double) -> Self { Self(x: a.x * k, y: a.y * k) }
    func dot(_ o: Self) -> Double { x * o.x + y * o.y }
    var length: Double { (x * x + y * y).squareRoot() }
}

/// The joints the interaction reads, of the followed person ("left" is the person's own left). Nil: not seen.
struct InteractionBody: Equatable, Sendable {
    var leftShoulder: InteractionPoint?
    var rightShoulder: InteractionPoint?
    var leftHip: InteractionPoint?
    var rightHip: InteractionPoint?
    var leftWrist: InteractionPoint?
    var rightWrist: InteractionPoint?
}

/// Whether the live tracker is sure it follows one person (LiveSubjectTracker).
enum InteractionParticipant: Equatable, Sendable {
    case locked
    /// Someone else in view and the tracker cannot tell who is who.
    case ambiguous
    case lost
}

/// One live sample.
struct InteractionSample: Equatable, Sendable {
    /// Acquisition time of the camera frame (host clock seconds), not when it arrived.
    var t: Double
    /// The camera configuration's generation: a new one (another station, a restarted camera) starts afresh.
    var generation: UInt64
    var participant: InteractionParticipant
    var body: InteractionBody?
}

enum InteractionHand: String, Codable, Sendable, CaseIterable {
    case left, right
    /// Whichever is raised first (the higher one if both are).
    case either
}

enum InteractionZone: String, Codable, Sendable {
    case left, right
}

/// One person's way of choosing (kept apart from any health data; nothing is inferred from it).
struct InteractionProfile: Codable, Equatable, Sendable {
    var hand: InteractionHand = .either
    /// The wrist counts as raised this far below its shoulder or higher, in torso lengths (0.35: about chest height;
    /// no reaching up is needed). Lowered: `releaseMargin` further down.
    var raise = 0.35
    var releaseMargin = 0.2
    /// Where the raised hand rests across, from its shoulder towards its own side of the screen (torso lengths), and
    /// the half-width of the neutral band around it: a choice is this far towards it.
    var neutral = 0.2
    var neutralBand = 0.18
    /// Inside a zone, the hand may come back this much towards neutral before it leaves the zone.
    var hysteresis = 0.06
    /// Seconds of holding still on a choice (0.5 … 3).
    var dwell = 1.2
    /// Seconds the hand must be up before the zones work, and down before the next command.
    var activation = 0.4
    var release = 0.4
    /// A longer gap between samples clears the dwell.
    var maxGap = 0.25
    /// A hand faster than this (torso lengths a second) adds nothing to the dwell.
    var stability = 1.2
    /// Seconds of following the same person again before control comes back.
    var reacquire = 0.6
    /// The TV shows the person as in a mirror (their right hand on the screen's right).
    var mirrored = true
    /// Seconds after which a hand that is not seen, while the shoulders are, counts as lowered. Nil (the whole body is
    /// in the picture): only a hand seen below the lowered line does. Set for upper-body framing, where a lowered hand
    /// leaves the picture.
    var unseenLowered: Double? = nil

    var dwellSeconds: Double { min(3, max(0.5, dwell)) }
}

/// A choice made by the body.
struct InteractionCommand: Equatable, Sendable {
    let target: String
    let zone: InteractionZone
    /// The navigation window's epoch and the screen's revision it was made on.
    let epoch: UInt64
    let revision: UInt64
    /// Acquisition time of the sample that completed the hold.
    let t: Double
}

enum InteractionPhase: Equatable, Sendable {
    /// The navigation window is closed (an exercise is under way).
    case disarmed
    /// The person is not followed for sure.
    case frozen
    /// A hand is up from before (a command, a new screen, the window reopening): lower it first.
    case waitRelease
    /// No hand up.
    case idle
    /// A hand is going up (activation).
    case engaging
    /// A hand is up, between the choices.
    case engaged
    /// A hand is on a choice; the dwell fills.
    case hovering(InteractionZone)
}

/// Body coordinates of one hand: across the screen from its shoulder (positive: towards the hand's own side of the
/// screen) and down from it, in torso lengths.
struct HandPosition: Equatable, Sendable {
    let hand: InteractionHand
    let across: Double
    let down: Double
    /// Across the screen, positive to the screen's right (for the speed).
    let screen: Double
    /// The hand's own side of the screen: +1 the right, −1 the left.
    let side: Double
}

enum InteractionGeometry {
    /// The person's own axes in the picture and their torso length, or nil when the pose cannot carry a choice
    /// (shoulders missing, a body seen edge-on, too small).
    static func frame(_ b: InteractionBody) -> (shoulderMid: InteractionPoint, across: InteractionPoint, down: InteractionPoint, length: Double)? {
        guard let ls = b.leftShoulder, let rs = b.rightShoulder else { return nil }
        let line = ls - rs
        let width = line.length
        guard width > 0.01 else { return nil }
        // From the person's right shoulder to their left: across the picture as the camera sees them.
        let u = line * (1 / width)
        let down = InteractionPoint(x: -u.y, y: u.x)
        let mid = (ls + rs) * 0.5
        var length = width * 1.35
        if let lh = b.leftHip, let rh = b.rightHip {
            let torso = ((lh + rh) * 0.5 - mid).length
            if torso > 0.02 { length = torso }
        }
        // Edge-on (the shoulders nearly one behind the other) or a person too small to point with.
        guard length > 0.04, width / length > 0.3 else { return nil }
        return (mid, u, down, length)
    }

    /// Where each visible hand is.
    static func hands(_ b: InteractionBody, mirrored: Bool) -> [HandPosition] {
        guard let f = frame(b) else { return [] }
        // The screen's rightward direction in the picture. `across` runs from the person's right shoulder to their left:
        // the picture's +x for a person facing the camera, which is the screen's right as the camera sees it and its
        // left in a mirror (the person's right hand then on the screen's right).
        let screenRight = f.across * (mirrored ? -1 : 1)
        var out: [HandPosition] = []
        for (hand, wrist, shoulder) in [(InteractionHand.left, b.leftWrist, b.leftShoulder), (.right, b.rightWrist, b.rightShoulder)] {
            guard let w = wrist, let s = shoulder else { continue }
            let d = w - s
            let screen = d.dot(screenRight) / f.length
            // The hand's own side of the screen: where its shoulder is from the middle.
            let side: Double = (s - f.shoulderMid).dot(screenRight) >= 0 ? 1 : -1
            out.append(HandPosition(hand: hand, across: screen * side, down: d.dot(f.down) / f.length, screen: screen, side: side))
        }
        return out
    }
}

struct PoseInteraction: Sendable {
    private(set) var profile: InteractionProfile
    private(set) var phase: InteractionPhase = .disarmed
    /// Rises each time the window closes and after each command.
    private(set) var epoch: UInt64 = 0
    private(set) var revision: UInt64 = 0
    /// The choices of the screen on show.
    private(set) var targets: [InteractionZone: String] = [:]
    /// How full the dwell is (0 … 1).
    private(set) var progress = 0.0
    /// The hand in use and where it is (for the TV's hand marker).
    private(set) var position: HandPosition?
    /// Every hand that may choose has been lowered for `release` (seen lowered, or — `unseenLowered` — out of the
    /// picture for that long). Kept in a closed window too; the next choice needs it, a start does not wait for it.
    private(set) var handsLowered = false

    private var windowOpen = false
    private var generation: UInt64?
    private var lastT: Double?
    private var lastHand: (screen: Double, down: Double)?
    private var activeHand: InteractionHand?
    private var raisedSince: Double?
    private var lowSince: Double?
    /// Since when each hand has not been seen while the shoulders were (for `unseenLowered`).
    private var unseenLeftSince: Double?
    private var unseenRightSince: Double?
    private var lockedSince: Double?
    private var needsRelease = true
    private var frozen = false
    private var zone: InteractionZone?
    private var held = 0.0

    init(profile: InteractionProfile = InteractionProfile()) {
        self.profile = profile
    }

    mutating func setProfile(_ p: InteractionProfile) {
        profile = p
        clearHold()
        needsRelease = true
    }

    /// Open the navigation window (menus, setup, ready, rest, review) or close it (an exercise under way). Opening
    /// asks for a lowered hand first; closing makes every command made before it out of date.
    mutating func setWindow(open: Bool) {
        guard open != windowOpen else { return }
        windowOpen = open
        clearHold()
        needsRelease = true
        if !open {
            epoch &+= 1
            phase = .disarmed
        } else {
            phase = .waitRelease
        }
    }

    /// A new screen with its choices (an empty zone has none). A hand that is up stays without effect until lowered,
    /// so a hold that chose on the screen before cannot choose again on this one.
    mutating func present(_ targets: [InteractionZone: String], revision: UInt64) {
        self.targets = targets
        self.revision = revision
        clearHold()
        if activeHand != nil || raisedSince != nil { needsRelease = true }
        if windowOpen, !frozen, needsRelease { phase = .waitRelease }
    }

    /// One live sample. Returns a command when a hold completes.
    mutating func update(_ s: InteractionSample) -> InteractionCommand? {
        // A new camera configuration: nothing of the old one carries over.
        if generation != s.generation {
            let first = generation == nil
            generation = s.generation
            lastT = nil
            lastHand = nil
            activeHand = nil
            raisedSince = nil
            lowSince = nil
            unseenLeftSince = nil
            unseenRightSince = nil
            clearHold()
            if !first { needsRelease = true }
        }
        // Not newer than the last sample: a late or repeated frame.
        if let t = lastT, s.t <= t { return nil }
        let gap = lastT.map { s.t - $0 }
        lastT = s.t

        // One person, followed for sure.
        guard s.participant == .locked else {
            lockedSince = nil
            frozen = true
            activeHand = nil
            raisedSince = nil
            lowSince = nil
            unseenLeftSince = nil
            unseenRightSince = nil
            position = nil
            handsLowered = false
            clearHold()
            phase = windowOpen ? .frozen : .disarmed
            return nil
        }
        if lockedSince == nil { lockedSince = s.t }
        if frozen {
            guard let since = lockedSince, s.t - since >= profile.reacquire else {
                phase = windowOpen ? .frozen : .disarmed
                return nil
            }
            frozen = false
            needsRelease = true
        }

        // A gap: the dwell starts again (it never counts time it did not see).
        let fresh = gap.map { $0 <= profile.maxGap } ?? false
        if !fresh {
            clearHold()
            lastHand = nil
            // Time that was not seen is never counted, for an unseen hand either.
            unseenLeftSince = nil
            unseenRightSince = nil
        }

        let hands = s.body.map { InteractionGeometry.hands($0, mirrored: profile.mirrored) } ?? []
        let raised = hands.filter { $0.down < profile.raise && wants($0.hand) }
        // How long each hand has been out of sight while the shoulders are seen (the person is there, facing the
        // camera; the hand is below the picture or under the table).
        let framed = s.body.flatMap { InteractionGeometry.frame($0) } != nil
        if framed, !hands.contains(where: { $0.hand == .left }) {
            if unseenLeftSince == nil { unseenLeftSince = s.t }
        } else {
            unseenLeftSince = nil
        }
        if framed, !hands.contains(where: { $0.hand == .right }) {
            if unseenRightSince == nil { unseenRightSince = s.t }
        } else {
            unseenRightSince = nil
        }
        // Lowered: every hand that may choose is seen below the lowered line. A hand out of view is not taken as
        // lowered (it may still be up), so the TV asks for both hands down, in view — except with upper-body framing
        // (`unseenLowered`), where a hand unseen for that long counts as lowered.
        let choosing: [InteractionHand] = profile.hand == .either ? [.left, .right] : [profile.hand]
        let anyLowEnough = choosing.allSatisfy { h in
            if let p = hands.first(where: { $0.hand == h }) { return p.down > profile.raise + profile.releaseMargin }
            guard let wait = profile.unseenLowered, let since = h == .left ? unseenLeftSince : unseenRightSince else { return false }
            return s.t - since >= wait
        }

        // Lowered for `release`: the next command may come.
        if anyLowEnough {
            if lowSince == nil { lowSince = s.t }
        } else {
            lowSince = nil
        }
        handsLowered = lowSince.map { s.t - $0 >= profile.release } ?? false
        if needsRelease, handsLowered {
            needsRelease = false
        }

        guard windowOpen else {
            activeHand = nil
            raisedSince = nil
            position = nil
            phase = .disarmed
            return nil
        }
        if needsRelease {
            activeHand = nil
            raisedSince = nil
            position = nil
            clearHold()
            phase = .waitRelease
            return nil
        }

        // The hand in use: kept while it stays up (between the raise and lowered lines it is still up).
        if let h = activeHand, let p = hands.first(where: { $0.hand == h }), p.down <= profile.raise + profile.releaseMargin {
            position = p
        } else {
            activeHand = nil
            position = nil
            if let p = raised.min(by: { $0.down < $1.down }) {
                activeHand = p.hand
                position = p
                raisedSince = s.t
            } else {
                raisedSince = nil
            }
        }
        guard let p = position else {
            clearHold()
            phase = .idle
            return nil
        }
        if let since = raisedSince, s.t - since < profile.activation {
            clearHold()
            phase = .engaging
            lastHand = (p.screen, p.down)
            return nil
        }

        // Which choice the hand is on, if any: how far it is from its resting place, towards the screen's right.
        let towardsScreenRight = (p.across - profile.neutral) * p.side
        let band = profile.neutralBand
        var now: InteractionZone?
        switch zone {
        case .right? where towardsScreenRight > band - profile.hysteresis: now = .right
        case .left? where towardsScreenRight < -(band - profile.hysteresis): now = .left
        default:
            if towardsScreenRight > band { now = .right } else if towardsScreenRight < -band { now = .left }
        }
        if let z = now, targets[z] == nil { now = nil }
        if now != zone {
            zone = now
            held = 0
            progress = 0
        }
        guard let z = zone, let target = targets[z] else {
            phase = .engaged
            lastHand = (p.screen, p.down)
            return nil
        }
        phase = .hovering(z)

        // Only fresh, still samples fill the dwell.
        let dt = fresh ? (gap ?? 0) : 0
        var moved = 0.0
        if let last = lastHand {
            let dx: Double = p.screen - last.screen, dy: Double = p.down - last.down
            moved = (dx * dx + dy * dy).squareRoot()
        }
        let speed = moved / max(dt, 1e-3)
        lastHand = (p.screen, p.down)
        guard dt > 0, speed <= profile.stability else { return nil }
        held += dt
        progress = min(1, held / profile.dwellSeconds)
        guard held >= profile.dwellSeconds else { return nil }

        let command = InteractionCommand(target: target, zone: z, epoch: epoch, revision: revision, t: s.t)
        epoch &+= 1
        clearHold()
        needsRelease = true
        lowSince = nil
        phase = .waitRelease
        return command
    }

    private func wants(_ h: InteractionHand) -> Bool { profile.hand == .either || profile.hand == h }

    private mutating func clearHold() {
        zone = nil
        held = 0
        progress = 0
    }
}

/// The session's side: accepts a body's command only for the screen it presented, in its window, once.
struct InteractionGate: Sendable {
    enum Rejection: Equatable, Sendable {
        case closed, staleRevision, staleEpoch, notAllowed, duplicate
    }

    private(set) var open = false
    private(set) var revision: UInt64 = 0
    private(set) var epoch: UInt64 = 0
    private(set) var allowed: Set<String> = []
    private var used = false

    /// What the session shows now: its revision, the interaction's epoch when it was shown, and its choices.
    mutating func present(allowed: Set<String>, revision: UInt64, epoch: UInt64, open: Bool) {
        self.allowed = allowed
        self.revision = revision
        self.epoch = epoch
        self.open = open
        used = false
    }

    mutating func close() {
        open = false
        allowed = []
    }

    /// Nil: accepted (and the screen takes no further body command until presented again).
    mutating func accept(_ c: InteractionCommand) -> Rejection? {
        guard open else { return .closed }
        guard c.revision == revision else { return .staleRevision }
        guard !used else { return .duplicate }
        guard c.epoch == epoch else { return .staleEpoch }
        guard allowed.contains(c.target) else { return .notAllowed }
        used = true
        return nil
    }
}
