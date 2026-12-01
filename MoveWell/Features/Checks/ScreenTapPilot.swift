// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// Gate C: the screenTap protocol (ProtocolKit, ProtocolLibrary/definitions/screenTap.yaml) run in shadow beside the
// existing tapping logic (TapAttempt in TouchTestView). Off unless a developer turns it on (research or Debug builds
// only, `ScreenTapShadow.flag` in UserDefaults).
//
// One system issues physical effects — the existing one. The shadow receives the same events as they happen (the
// answers, each attempt, Go, every touch with its own timestamp, the timer, a cancel or an interruption, the save),
// answers its own effect requests itself without doing anything, and at the end of each hand compares the hand it
// recorded with TapAttempt's: the touches counted (down and up), the late ones, a touch still down. Differences are
// collected in `divergences` (printed in Debug); nothing the person sees or the app saves depends on the shadow, and
// a protocol that cannot be loaded simply means no shadow.
//
// A known, accepted difference: a finger still down when the next hand starts — TapAttempt keeps waiting for its lift
// until the save, the protocol closes the hand when the next one begins. Foundation only
// (Checks/linux/protocol_main.swift runs both on the same event fixtures).

import Foundation

final class ScreenTapShadow {
    static let flag = "developer.protocolPilot.screenTapShadow"

    /// Research or Debug builds, and only when turned on.
    static var isEnabled: Bool {
        #if DEBUG || MOVEWELL_RESEARCH
        return UserDefaults.standard.bool(forKey: flag)
        #else
        return false
        #endif
    }

    /// The compiled protocol bundled with the app (nil: not bundled, or it fails its checks).
    static func bundled() -> CompiledProtocol? {
        guard let url = Bundle.main.url(forResource: "screenTap.protocol", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? CompiledProtocol.load(data)
    }

    let execution: ProtocolExecution
    private(set) var divergences: [String] = []
    private var identity: ExecutionIdentity
    private var sequence: [String: UInt64] = [:]
    private var pending: [EffectKind: String] = [:]
    private var trialIDs: [String: UUID] = [:]
    /// The hand whose observations are still open (a lift may come after Stop).
    private var openHand: String?
    private let domain: String

    init(compiled: CompiledProtocol, sessionID: UUID?, instanceID: UUID = UUID()) {
        identity = ExecutionIdentity(sessionID: sessionID ?? instanceID, instanceID: instanceID, trialID: instanceID, attemptID: instanceID)
        execution = ProtocolExecution(compiled: compiled, identity: identity, store: MemoryJournalStore())
        domain = compiled.definition.acquisition.timeDomain
    }

    var state: ProtocolRuntimeState { execution.state }

    // MARK: the events, as TouchTestView sees them

    /// The safety answers, in CheckCatalog.safetyQuestions(.screenTap)'s order (the definition's required conditions
    /// are the same questions in the same order): no → satisfied, yes → not satisfied, unanswered → unknown.
    func eligibility(_ answers: [Bool?]) {
        let ids = execution.compiled.definition.safety.requiredConditions
        var c: [String: ProtocolConditionValue] = [:]
        for (i, id) in ids.enumerated() {
            let a = i < answers.count ? answers[i] : nil
            c[id] = a.map { $0 ? .notSatisfied : .satisfied } ?? .unknown
        }
        send(.eligibilityEvaluated(conditions: c), "ui")
    }

    /// The person read the setup and started (the app's setup screen is the instructions and the setup in one).
    func setUp() {
        let d = execution.compiled.definition
        send(.instructionsAcknowledged(revision: d.presentation.instructionRevision), "ui")
        send(.setupConfirmed(capabilities: d.execution.requiredCapabilities), "ui")
    }

    /// TapAttempt was created for `hand` (Start the test): a new attempt, started; the touch surface is there already.
    func attemptStarted(hand: String, attemptID: UUID) {
        closeOpenHand()
        let trialID = trialIDs[hand] ?? UUID()
        trialIDs[hand] = trialID
        identity.trialID = trialID
        identity.attemptID = attemptID
        send(.attemptBegan(trial: hand), "ui")
        send(.startRequested, "ui")
        send(.acquisitionReady, "devices", cause: .requestDevices)
    }

    /// Go was accepted by TapAttempt at `t` (touch clock).
    func go(at t: Double) { send(.cueDelivered(source: TapAttempt.goSource), "speech", at: t, cause: .deliverCue) }
    func touchDown(x: Double, y: Double, at t: Double) { send(.touchDown(x: x, y: y), "touch", at: t) }
    func touchUp(at t: Double) { send(.touchUp, "touch", at: t) }

    /// The timer ended TapAttempt's window. The hand stays open for a lift until the next hand or the save.
    func deadline(hand: String) {
        send(.deadlineReached, "timer", cause: .scheduleDeadline)
        openHand = hand
    }

    /// The attempt was cancelled: start again or the test cancelled (a stop), or the app left the screen or the area
    /// changed (an interruption).
    func cancelled(interruption: Bool, reason: String) {
        send(interruption ? .safetyInterruption(reason: reason) : .stopRequested(reason: reason), "ui")
        send(.cleanupConfirmed, "devices")
    }

    /// The save: the raw touches committed (their SHA-256), the result confirmed and saved under the instance.
    func saved(trace: Data) {
        closeOpenHand()
        send(.artifactsCommitted(manifest: ContentDigest.sha256Hex(trace)), "store")
        send(.resultConfirmed, "ui")
        send(.resultCommitted(receipt: identity.instanceID.uuidString), "store", cause: .publishResult)
        if execution.compiled.definition.workflow.state(state.state)?.terminal != "committed" {
            divergences.append("the save did not commit the protocol (it is in \(state.state))")
        }
    }

    // MARK: comparison

    /// The hand as the protocol recorded it against TapAttempt's: the same touches counted, late and held.
    @discardableResult
    func compare(_ legacy: TapAttempt) -> [String] {
        closeOpenHand()
        guard let mine = state.trials.last(where: { $0.attemptID == legacy.id }) else {
            let d = ["\(legacy.hand): the protocol has no record of attempt \(legacy.id)"]
            divergences += d
            return d
        }
        var out: [String] = []
        let theirs = legacy.trial
        if (theirs != nil) != (mine.outcome == "completed") { out.append("\(legacy.hand): completed \(theirs != nil) vs \(mine.outcome)") }
        let a = theirs?.events ?? [], b = mine.taps
        if a.count != b.count {
            out.append("\(legacy.hand): \(a.count) taps vs \(b.count)")
        } else {
            for (i, (x, y)) in zip(a, b).enumerated() where abs(x.down - y.down) > 1e-9 || abs(x.up - y.up) > 1e-9 || x.x != y.x || x.y != y.y {
                out.append("\(legacy.hand): tap \(i) differs")
            }
        }
        if let t = theirs {
            if (t.lateTouches ?? 0) != mine.lateTouches { out.append("\(legacy.hand): late \(t.lateTouches ?? 0) vs \(mine.lateTouches)") }
            if (t.heldAtEnd ?? 0) != mine.heldAtEnd { out.append("\(legacy.hand): held \(t.heldAtEnd ?? 0) vs \(mine.heldAtEnd)") }
        }
        divergences += out
        return out
    }

    // MARK: private

    private func closeOpenHand() {
        guard openHand != nil else { return }
        openHand = nil
        send(.trialRecorded, "ui")
    }

    private func send(_ p: ProtocolEventPayload, _ producer: String, at t: Double = 0, cause: EffectKind? = nil) {
        let n = (sequence[producer] ?? 0) + 1
        sequence[producer] = n
        let e = ProtocolEventEnvelope(id: UUID(), identity: identity, producerID: producer, producerSequence: n,
                                      causationEffectID: cause.flatMap { pending[$0] }, time: ProtocolEventTime(domain, t), payload: p)
        do {
            let r = try execution.submit(e)
            // The shadow issues no effect: it only remembers each one's ID, to answer it as the app does the real thing.
            for effect in r.effects { pending[effect.kind] = effect.id }
        } catch {
            divergences.append("\(p.type): \(error)")
        }
    }
}
