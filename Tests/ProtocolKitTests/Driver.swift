// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// Test support: the compiled protocols in the repository, and a driver that sends events the way an adapter would
// (each producer counting from 1, effects answered by their IDs, deterministic event IDs).
import Foundation
@testable import ProtocolKit

enum Repo {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static func url(_ path: String) -> URL { root.appendingPathComponent(path) }
    static func compiled(_ name: String) throws -> CompiledProtocol {
        try CompiledProtocol.load(Data(contentsOf: url("MoveWell/Protocol/Resources/\(name).protocol.json")))
    }
    static func definition(_ name: String) throws -> ProtocolDefinition { try compiled(name).definition }
}

func fixedUUID(_ n: UInt64) -> UUID {
    var b = [UInt8](repeating: 0, count: 16)
    for i in 0..<8 { b[15 - i] = UInt8(truncatingIfNeeded: n >> (UInt64(i) * 8)) }
    b[6] = 0x40 | (b[6] & 0x0F); b[8] = 0x80 | (b[8] & 0x3F)
    return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
}

final class Driver {
    let compiled: CompiledProtocol
    var execution: ProtocolExecution
    var identity: ExecutionIdentity
    private var sequence: [String: UInt64] = [:]
    private var counter: UInt64 = 1000
    /// The latest effect of each kind asked for (what an adapter would answer).
    private(set) var effects: [EffectKind: ProtocolEffect] = [:]
    private(set) var log: [ProtocolEventEnvelope] = []
    let domain: String

    init(_ compiled: CompiledProtocol, store: ProtocolJournalStore = MemoryJournalStore(), session: UUID = fixedUUID(1), instance: UUID = fixedUUID(2)) {
        self.compiled = compiled
        identity = ExecutionIdentity(sessionID: session, instanceID: instance, trialID: fixedUUID(3), attemptID: fixedUUID(4))
        execution = ProtocolExecution(compiled: compiled, identity: identity, store: store)
        domain = compiled.definition.acquisition.timeDomain
    }

    func nextID() -> UUID { counter += 1; return fixedUUID(counter) }

    func envelope(_ p: ProtocolEventPayload, producer: String, at t: Double, domain d: String? = nil, cause: EffectKind? = nil,
                  identity id: ExecutionIdentity? = nil, sequence seqOverride: UInt64? = nil) -> ProtocolEventEnvelope {
        let n = seqOverride ?? ((sequence[producer] ?? 0) + 1)
        if seqOverride == nil { sequence[producer] = n }
        return ProtocolEventEnvelope(id: nextID(), identity: id ?? identity, producerID: producer, producerSequence: n,
                                     causationEffectID: cause.flatMap { effects[$0]?.id }, time: ProtocolEventTime(d ?? domain, t), payload: p)
    }

    @discardableResult
    func send(_ p: ProtocolEventPayload, producer: String = "ui", at t: Double = 0, domain d: String? = nil, cause: EffectKind? = nil,
              identity id: ExecutionIdentity? = nil, sequence seqOverride: UInt64? = nil) throws -> ProtocolReduction {
        let e = envelope(p, producer: producer, at: t, domain: d, cause: cause, identity: id, sequence: seqOverride)
        log.append(e)
        let r = try execution.submit(e)
        for effect in r.effects { effects[effect.kind] = effect }
        return r
    }

    var state: ProtocolRuntimeState { execution.state }

    func gates(_ conditions: [String: ProtocolConditionValue]? = nil) throws {
        let d = compiled.definition
        try send(.eligibilityEvaluated(conditions: conditions ?? Dictionary(uniqueKeysWithValues: d.safety.requiredConditions.map { ($0, .satisfied) })))
        try send(.instructionsAcknowledged(revision: d.presentation.instructionRevision))
        try send(.setupConfirmed(capabilities: d.execution.requiredCapabilities))
    }

    @discardableResult
    func begin(_ trial: String) throws -> ProtocolReduction {
        identity.trialID = trial == "right" ? fixedUUID(10) : fixedUUID(11)
        identity.attemptID = nextID()
        return try send(.attemptBegan(trial: trial))
    }

    /// Start, devices ready, the cue at `cue` (seconds on the acquisition clock).
    func start(cue: Double) throws {
        try send(.startRequested)
        try send(.acquisitionReady, producer: "devices", cause: .requestDevices)
        try send(.cueDelivered(source: compiled.definition.acquisition.cue.source), producer: "speech", at: cue, cause: .deliverCue)
    }

    func tap(_ down: Double, _ up: Double, x: Double = 100, y: Double = 100) throws {
        try send(.touchDown(x: x, y: y), producer: "touch", at: down)
        try send(.touchUp, producer: "touch", at: up)
    }

    func end() throws {
        try send(.deadlineReached, producer: "timer", cause: .scheduleDeadline)
        try send(.trialRecorded)
    }

    func hand(_ trial: String, cue: Double, taps: [(Double, Double)]) throws {
        try begin(trial)
        try start(cue: cue)
        for (d, u) in taps { try tap(d, u) }
        try end()
    }

    func commit() throws {
        try send(.artifactsCommitted(manifest: ContentDigest.sha256Hex(Data("trace".utf8))), producer: "store")
        try send(.resultConfirmed)
        try send(.resultCommitted(receipt: identity.instanceID.uuidString), producer: "store", cause: .publishResult)
    }
}
