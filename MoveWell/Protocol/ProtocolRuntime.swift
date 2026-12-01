// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The protocol runtime (PROTOCOL_RUNTIME.md): a pure reducer from (state, event, definition) to the next state, the
// effects to ask adapters for, and what became of the event. It has no clock, no random numbers, no files, no UI and
// no devices: every nondeterministic input — times, IDs, what a device saw — arrives inside an event. So the same
// events give the same state, and replaying a journal does nothing to the world (its effects are returned, not run).
//
// Rules no definition can change (the platform safety policy, movewell.platform.safety@1.0.0):
//   - stopRequested / safetyInterruption from any state that is not terminal → the definition's stopping state, with
//     stopAcquisition then releaseResources; the attempt is invalidated and can never become a completed result;
//     cleanupConfirmed then ends it as canceled (a stop) or interrupted (a safety interruption, a relaunch).
//   - events of another session or instance are rejected; events of another attempt, repeated or out of order for
//     their producer, are ignored: they never change the current attempt.
//   - a sample counts only inside the window locked at the cue (cue + window length, on the acquisition clock); a
//     late timer ends the window but never lengthens it.
//   - attempts per trial are bounded (execution.attemptLimitPerTrial).
// Foundation only.

import Foundation

public struct ExecutionIdentity: Codable, Hashable, Sendable {
    public var sessionID: UUID
    public var instanceID: UUID
    public var trialID: UUID
    public var attemptID: UUID
    public init(sessionID: UUID, instanceID: UUID, trialID: UUID, attemptID: UUID) {
        self.sessionID = sessionID
        self.instanceID = instanceID
        self.trialID = trialID
        self.attemptID = attemptID
    }
}

/// A time and the clock it is on. Clocks are never assumed equal: each has its own name.
public struct ProtocolEventTime: Codable, Hashable, Sendable {
    /// wallUTC (display only), hostUptime, touchHostUptime, videoPTS, …
    public var domain: String
    public var seconds: Double
    public init(_ domain: String, _ seconds: Double) {
        self.domain = domain
        self.seconds = seconds
    }
}

/// A condition's value at eligibility: unknown is its own value, never taken as satisfied.
public enum ProtocolConditionValue: String, Codable, Sendable { case satisfied, notSatisfied, unknown }

public enum ProtocolEventPayload: Codable, Equatable, Sendable {
    case eligibilityEvaluated(conditions: [String: ProtocolConditionValue])
    case instructionsAcknowledged(revision: String)
    case setupConfirmed(capabilities: [String])
    /// A new attempt of a trial (the definition's trial ID: "right", "left"); its IDs come with the envelope.
    case attemptBegan(trial: String)
    case startRequested
    case acquisitionReady
    case cueDelivered(source: String)
    case touchDown(x: Double, y: Double)
    case touchUp
    case deadlineReached
    /// The attempt's observations are final (the adapter waited for a lift, if any).
    case trialRecorded
    case artifactsCommitted(manifest: String)
    case resultConfirmed
    case resultCommitted(receipt: String)
    case stopRequested(reason: String)
    case safetyInterruption(reason: String)
    case cleanupConfirmed

    /// The name transitions use.
    public var type: String {
        switch self {
        case .eligibilityEvaluated: return "eligibilityEvaluated"
        case .instructionsAcknowledged: return "instructionsAcknowledged"
        case .setupConfirmed: return "setupConfirmed"
        case .attemptBegan: return "attemptBegan"
        case .startRequested: return "startRequested"
        case .acquisitionReady: return "acquisitionReady"
        case .cueDelivered: return "cueDelivered"
        case .touchDown: return "touchDown"
        case .touchUp: return "touchUp"
        case .deadlineReached: return "deadlineReached"
        case .trialRecorded: return "trialRecorded"
        case .artifactsCommitted: return "artifactsCommitted"
        case .resultConfirmed: return "resultConfirmed"
        case .resultCommitted: return "resultCommitted"
        case .stopRequested: return "stopRequested"
        case .safetyInterruption: return "safetyInterruption"
        case .cleanupConfirmed: return "cleanupConfirmed"
        }
    }

    /// Every event type there is (the validator checks transitions name only these).
    public static let types: Set<String> = ["eligibilityEvaluated", "instructionsAcknowledged", "setupConfirmed", "attemptBegan",
                                            "startRequested", "acquisitionReady", "cueDelivered", "touchDown", "touchUp",
                                            "deadlineReached", "trialRecorded", "artifactsCommitted", "resultConfirmed",
                                            "resultCommitted", "stopRequested", "safetyInterruption", "cleanupConfirmed"]
    /// Handled by the runtime itself, never by a definition's transitions.
    public static let builtIn: Set<String> = ["attemptBegan", "touchDown", "touchUp", "stopRequested", "safetyInterruption", "cleanupConfirmed"]
}

public struct ProtocolEventEnvelope: Codable, Equatable, Sendable {
    public var id: UUID
    public var identity: ExecutionIdentity
    /// Who produced it (touchSurface, speech, timer, ui, store, recovery) and its own count, starting at 1.
    public var producerID: String
    public var producerSequence: UInt64
    /// The effect this answers (acquisitionReady answers requestDevices, …).
    public var causationEffectID: String?
    public var time: ProtocolEventTime
    public var payload: ProtocolEventPayload

    public init(id: UUID, identity: ExecutionIdentity, producerID: String, producerSequence: UInt64,
                causationEffectID: String? = nil, time: ProtocolEventTime, payload: ProtocolEventPayload) {
        self.id = id
        self.identity = identity
        self.producerID = producerID
        self.producerSequence = producerSequence
        self.causationEffectID = causationEffectID
        self.time = time
        self.payload = payload
    }
}

/// An effect asked of an adapter. Its ID is derived from the attempt and the revision, so replay gives the same IDs.
public struct ProtocolEffect: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var kind: EffectKind
    public var attemptID: UUID
}

/// A touch that counted: when it came down and lifted (seconds from the cue) and where (the attempt's frozen area).
public struct ProtocolTap: Codable, Equatable, Sendable {
    public var down: Double
    public var up: Double
    public var x: Double
    public var y: Double
}

public struct ProtocolTrialOutcome: Codable, Equatable, Sendable {
    public var trial: String
    public var trialID: UUID
    public var attemptID: UUID
    /// completed | interrupted | canceled
    public var outcome: String
    public var taps: [ProtocolTap]
    public var lateTouches: Int
    public var heldAtEnd: Int
    public var cue: ProtocolEventTime?
}

public struct ProtocolRuntimeState: Codable, Equatable, Sendable {
    public var definition: ProtocolReference
    public var identity: ExecutionIdentity
    public var state: String
    /// Accepted events so far: the runtime's own sequence, apart from producers' sequences and sample times.
    public var revision: UInt64 = 0
    public var producerHighWater: [String: UInt64] = [:]
    public var pendingEffects: [ProtocolEffect] = []
    public var trial: String?
    /// Attempts begun per trial.
    public var attemptsByTrial: [String: Int] = [:]
    /// The cue and the window locked at it (acquisition clock).
    public var cue: ProtocolEventTime?
    public var deadline: Double?
    public var taps: [ProtocolTap] = []
    public var lateTouches = 0
    /// A touch down in the window, not lifted yet (its time on the acquisition clock and place).
    public var openTouch: ProtocolTap?
    /// A stop or interruption reached this attempt: it can never be completed.
    public var invalidated = false
    public var stopReason: String?
    /// The definition's own transitions have reached the attempt entry (eligibility, instructions, setup passed):
    /// only then may attempts begin — a stop before that never opens a way around them.
    public var gatesPassed = false
    public var trials: [ProtocolTrialOutcome] = []
    public var manifest: String?
    public var receipt: String?

    public init(definition: ProtocolReference, identity: ExecutionIdentity, state: String) {
        self.definition = definition
        self.identity = identity
        self.state = state
    }
}

public enum ProtocolDisposition: Equatable, Sendable {
    case accepted
    /// Not for this attempt, repeated, late or out of turn: recorded in diagnostics, the formal state unchanged.
    case ignored(String)
    /// Not acceptable at all (another session, a guard that failed, the attempt limit): the formal state unchanged.
    case rejected(String)
}

public struct ProtocolReduction: Equatable, Sendable {
    public var state: ProtocolRuntimeState
    public var disposition: ProtocolDisposition
    /// New effects to dispatch, in order (only for an accepted event).
    public var effects: [ProtocolEffect]
}

public enum ProtocolRuntimeError: Error, Equatable {
    /// The definition is not the one this execution is pinned to (no silent substitution).
    case definitionMismatch(expected: ProtocolReference, got: ProtocolReference)
}

public enum ProtocolRuntime {
    public static let version = "protocolkit-runtime/1"
    public static let platformPolicy = "movewell.platform.safety@1.0.0"

    /// The state before any event: pinned to the definition and the instance.
    public static func start(_ compiled: CompiledProtocol, identity: ExecutionIdentity) -> ProtocolRuntimeState {
        ProtocolRuntimeState(definition: compiled.reference, identity: identity, state: compiled.definition.workflow.initial)
    }

    public static func reduce(_ state: ProtocolRuntimeState, _ event: ProtocolEventEnvelope,
                              using compiled: CompiledProtocol) throws -> ProtocolReduction {
        guard compiled.reference == state.definition else {
            throw ProtocolRuntimeError.definitionMismatch(expected: state.definition, got: compiled.reference)
        }
        let d = compiled.definition
        let wf = d.workflow
        var s = state
        func ignored(_ why: String) -> ProtocolReduction { ProtocolReduction(state: state, disposition: .ignored(why), effects: []) }
        func rejected(_ why: String) -> ProtocolReduction { ProtocolReduction(state: state, disposition: .rejected(why), effects: []) }

        // Identity: another session or instance is never this execution.
        guard event.identity.sessionID == s.identity.sessionID, event.identity.instanceID == s.identity.instanceID else {
            return rejected("another session or instance")
        }
        // Each producer's events in order, once.
        if let last = s.producerHighWater[event.producerID], event.producerSequence <= last {
            return ignored("repeated or out of order for \(event.producerID)")
        }
        let here = wf.state(s.state)
        let terminal = here?.terminal
        let type = event.payload.type

        // A new attempt: its trial and IDs come with the event.
        if case .attemptBegan(let trial) = event.payload {
            let boundary = here?.attemptEntry == true || ["completed", "interrupted", "canceled"].contains(terminal ?? "")
            guard boundary else { return rejected(terminal == "committed" ? "the instance is committed" : "an attempt is under way") }
            guard s.gatesPassed else { return rejected("eligibility, instructions and setup come first") }
            guard d.execution.trials.contains(where: { $0.id == trial }) else { return rejected("unknown trial \(trial)") }
            guard !s.trials.contains(where: { $0.trial == trial && $0.outcome == "completed" }) else { return rejected("trial \(trial) is complete") }
            let n = (s.attemptsByTrial[trial] ?? 0) + 1
            guard n <= d.execution.attemptLimitPerTrial else { return rejected("attempt limit for \(trial)") }
            guard let entry = wf.states.first(where: { $0.attemptEntry == true }) else { return rejected("no attempt entry") }
            s.attemptsByTrial[trial] = n
            s.identity.trialID = event.identity.trialID
            s.identity.attemptID = event.identity.attemptID
            s.trial = trial
            resetAttempt(&s)
            s.state = entry.id
            return accept(s, event)
        }

        // Everything else is for the current attempt only.
        guard event.identity.attemptID == s.identity.attemptID, event.identity.trialID == s.identity.trialID else {
            return ignored("another attempt")
        }
        // An attempt that ended takes nothing more; after a completed one the instance's own steps go on (committing).
        if let t = terminal {
            guard t == "completed" else { return ignored("the attempt has ended (\(t))") }
            switch event.payload {
            case .stopRequested, .safetyInterruption, .cleanupConfirmed, .touchDown, .touchUp: return ignored("nothing under way")
            default: break
            }
        }

        // The platform's stop path, from any state that is not terminal.
        switch event.payload {
        case .stopRequested(let reason), .safetyInterruption(let reason):
            guard here?.stopping != true else { return ignored("already stopping") }
            guard let stopping = wf.states.first(where: { $0.stopping == true }) else { return rejected("no stopping state") }
            s.invalidated = true
            s.stopReason = (type == "safetyInterruption" ? "interruption:" : "stop:") + reason
            s.openTouch = nil
            s.state = stopping.id
            s.pendingEffects.removeAll { $0.kind != .publishResult }
            return accept(s, event, effects: [.stopAcquisition, .releaseResources])
        case .cleanupConfirmed:
            guard here?.stopping == true else { return ignored("nothing to clean up") }
            let end = (s.stopReason ?? "").hasPrefix("interruption:") ? "interrupted" : "canceled"
            guard let target = wf.states.first(where: { $0.terminal == end }) else { return rejected("no \(end) state") }
            s.pendingEffects.removeAll { $0.kind == .stopAcquisition || $0.kind == .releaseResources }
            recordTrial(&s, outcome: end)
            s.state = target.id
            return accept(s, event)
        default: break
        }

        // Samples: counted inside the window locked at the cue, by their own time.
        switch event.payload {
        case .touchDown(let x, let y):
            // After the timer (acceptsLifts only) a new touch belongs to no attempt; lifts are still taken.
            guard here?.acceptsSamples == true else { return ignored("not acquiring") }
            guard event.time.domain == d.acquisition.timeDomain, event.time.seconds.isFinite,
                  let cue = s.cue, let end = s.deadline else { return ignored("not on the acquisition clock") }
            guard event.time.seconds >= cue.seconds else { return ignored("before the cue") }
            guard event.time.seconds <= end else {
                s.lateTouches += 1
                return accept(s, event)
            }
            s.openTouch = ProtocolTap(down: event.time.seconds, up: event.time.seconds, x: x, y: y)
            return accept(s, event)
        case .touchUp:
            guard here?.acceptsSamples == true || here?.acceptsLifts == true else { return ignored("not acquiring") }
            guard var t = s.openTouch, let cue = s.cue, event.time.domain == d.acquisition.timeDomain, event.time.seconds.isFinite else {
                return ignored("no touch down")
            }
            s.openTouch = nil
            t.up = max(event.time.seconds, t.down) - cue.seconds
            t.down -= cue.seconds
            s.taps.append(t)
            return accept(s, event)
        default: break
        }

        // The definition's transitions: those from this state for this event, by priority; the first whose guard
        // passes is taken.
        let candidates = wf.transitions.filter { $0.from == s.state && $0.on == type }
            .sorted { ($0.priority ?? 0) > ($1.priority ?? 0) }
        guard !candidates.isEmpty else { return ignored("\(type) not expected in \(s.state)") }
        for t in candidates {
            guard t.guardExpr.map({ evaluate($0, s, event, d) }) ?? true else { continue }
            // Effects answered by this event are no longer pending.
            if let cause = event.causationEffectID { s.pendingEffects.removeAll { $0.id == cause } }
            switch event.payload {
            case .cueDelivered:
                s.cue = event.time
                s.deadline = event.time.seconds + Double(d.acquisition.window.lengthMs) / 1000
            case .trialRecorded:
                recordTrial(&s, outcome: "completed")
            case .artifactsCommitted(let manifest):
                s.manifest = manifest
            case .resultCommitted(let receipt):
                s.receipt = receipt
            default: break
            }
            s.state = t.to
            if wf.state(t.to)?.attemptEntry == true { s.gatesPassed = true }
            return accept(s, event, effects: t.effects ?? [])
        }
        return rejected("guard failed for \(type) in \(s.state)")
    }

    /// Reduces events one after another from `state`: what replaying a journal gives. Effects are returned, never run.
    public static func replay(_ events: [ProtocolEventEnvelope], from state: ProtocolRuntimeState,
                              using compiled: CompiledProtocol) throws -> (state: ProtocolRuntimeState, reductions: [ProtocolReduction]) {
        var s = state
        var out: [ProtocolReduction] = []
        for e in events {
            let r = try reduce(s, e, using: compiled)
            s = r.state
            out.append(r)
        }
        return (s, out)
    }

    // MARK: private

    private static func accept(_ s0: ProtocolRuntimeState, _ e: ProtocolEventEnvelope, effects kinds: [EffectKind] = []) -> ProtocolReduction {
        var s = s0
        s.revision += 1
        s.producerHighWater[e.producerID] = e.producerSequence
        let effects = kinds.enumerated().map { i, k in
            ProtocolEffect(id: "\(s.identity.attemptID.uuidString)#\(s.revision)#\(i)-\(k.rawValue)", kind: k, attemptID: s.identity.attemptID)
        }
        s.pendingEffects.append(contentsOf: effects)
        return ProtocolReduction(state: s, disposition: .accepted, effects: effects)
    }

    private static func resetAttempt(_ s: inout ProtocolRuntimeState) {
        s.cue = nil
        s.deadline = nil
        s.taps = []
        s.lateTouches = 0
        s.openTouch = nil
        s.invalidated = false
        s.stopReason = nil
        s.pendingEffects.removeAll { $0.kind != .publishResult }
    }

    private static func recordTrial(_ s: inout ProtocolRuntimeState, outcome: String) {
        guard let trial = s.trial else { return }
        s.trials.append(ProtocolTrialOutcome(trial: trial, trialID: s.identity.trialID, attemptID: s.identity.attemptID,
                                             outcome: outcome, taps: outcome == "completed" ? s.taps : [],
                                             lateTouches: s.lateTouches, heldAtEnd: s.openTouch == nil ? 0 : 1, cue: s.cue))
    }

    /// The approved predicates (ProtocolValidator.predicates lists them).
    static func evaluate(_ g: GuardExpression, _ s: ProtocolRuntimeState, _ e: ProtocolEventEnvelope, _ d: ProtocolDefinition) -> Bool {
        switch g {
        case .all(let gs): return gs.allSatisfy { evaluate($0, s, e, d) }
        case .any(let gs): return gs.contains { evaluate($0, s, e, d) }
        case .not(let inner): return !evaluate(inner, s, e, d)
        case .compare(let fact, let op, let value):
            guard let v = Self.fact(fact, s) else { return false }
            switch op {
            case .eq: return v == value
            case .ne: return v != value
            case .lt: return v < value
            case .le: return v <= value
            case .gt: return v > value
            case .ge: return v >= value
            }
        case .predicate(let name):
            func caused(by kind: EffectKind) -> Bool {
                guard let id = e.causationEffectID else { return false }
                return s.pendingEffects.contains { $0.id == id && $0.kind == kind }
            }
            switch name {
            case "eligibility.requiredSatisfied":
                // Unknown counts as not satisfied (safety.unknownHandling: notSatisfied).
                guard case .eligibilityEvaluated(let c) = e.payload else { return false }
                return d.safety.requiredConditions.allSatisfy { c[$0] == .satisfied }
            case "instructions.revisionMatches":
                guard case .instructionsAcknowledged(let r) = e.payload else { return false }
                return r == d.presentation.instructionRevision
            case "setup.capabilitiesAvailable":
                guard case .setupConfirmed(let caps) = e.payload else { return false }
                return Set(d.execution.requiredCapabilities).isSubset(of: Set(caps))
            case "attempt.current":
                return e.identity.attemptID == s.identity.attemptID
            case "attempt.begun":
                return s.trial != nil
            case "effect.requestDevices": return caused(by: .requestDevices)
            case "effect.deliverCue": return caused(by: .deliverCue)
            case "effect.scheduleDeadline": return caused(by: .scheduleDeadline)
            case "effect.commitArtifacts": return caused(by: .commitArtifacts)
            case "effect.publishResult": return caused(by: .publishResult)
            case "cue.timestampValid":
                guard case .cueDelivered(let source) = e.payload else { return false }
                return e.time.domain == d.acquisition.timeDomain && e.time.seconds.isFinite && source == d.acquisition.cue.source
            case "trials.allComplete":
                return d.execution.trials.allSatisfy { spec in s.trials.contains { $0.trial == spec.id && $0.outcome == "completed" } }
            case "artifacts.manifestPresent":
                guard case .artifactsCommitted(let m) = e.payload else { return false }
                return m.hasPrefix(ContentDigest.prefix)
            case "result.eligible":
                return !s.invalidated && s.manifest != nil
                    && d.execution.trials.allSatisfy { spec in s.trials.contains { $0.trial == spec.id && $0.outcome == "completed" } }
            case "result.receiptMatches":
                guard case .resultCommitted(let r) = e.payload else { return false }
                return caused(by: .publishResult) && r == s.identity.instanceID.uuidString
            default:
                return false                                        // not approved (the validator rejects it at load)
            }
        }
    }

    /// The facts comparisons may name.
    static func fact(_ name: String, _ s: ProtocolRuntimeState) -> Int? {
        switch name {
        case "attempt.number": return s.trial.flatMap { s.attemptsByTrial[$0] } ?? 0
        case "trials.completed": return s.trials.filter { $0.outcome == "completed" }.count
        case "taps.count": return s.taps.count
        default: return nil
        }
    }
}
