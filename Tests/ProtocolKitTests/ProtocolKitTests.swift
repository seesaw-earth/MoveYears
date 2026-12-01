// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
// ProtocolKit: the compiled protocol, its hash, the validator's gates, the reducer's rules, the journal and recovery,
// publication. The plan's Gate B acceptance criteria and tests T06, T07, T09, T10, T16, T17.
import XCTest
@testable import ProtocolKit

final class ContentAndCompilerTests: XCTestCase {
    func testSHA256MatchesFIPSExamples() {
        XCTAssertEqual(ContentDigest.sha256Hex(Data()), "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(ContentDigest.sha256Hex(Data("abc".utf8)), "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(ContentDigest.sha256Hex(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)),
                       "sha256:248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    }

    func testCanonicalJSONIsStrictAndOrdered() throws {
        let v = try CanonicalJSON.parse(Data(#" { "b": [1, -2, true, null], "a": "x\ny\u0001é" } "#.utf8))
        XCTAssertEqual(String(decoding: CanonicalJSON.serialize(v), as: UTF8.self), #"{"a":"x\ny\u0001é","b":[1,-2,true,null]}"#)
        for bad in [#"{"a":1.5}"#, #"{"a":1e3}"#, #"{"a":1,"a":2}"#, #"{"a":01}"#, #"[1,]"#, #"{"é":1}"#, #"{"a":9007199254740992}"#, #"[1] x"#] {
            XCTAssertThrowsError(try CanonicalJSON.parse(Data(bad.utf8)), bad)
        }
    }

    /// The Swift canonical bytes of the compiled file give the hash compile.py (Python) wrote: the two agree.
    func testCompiledProtocolLoadsWithTheHashTheCompilerWrote() throws {
        let c = try Repo.compiled("screenTap")
        XCTAssertEqual(c.reference.id, "moveyears.assessment.screenTap")
        XCTAssertEqual(c.definition.status, .experimental)
        XCTAssertEqual(c.definition.resultPolicy.clinicalScoring, "prohibited")
        XCTAssertTrue(ProtocolValidator.validate(c.definition).isEmpty)
        let lock = try CanonicalJSON.parse(Data(contentsOf: Repo.url("MoveWell/Protocol/Resources/protocols.lock.json")))
        guard case .array(let protocols)? = lock["protocols"] else { return XCTFail("no protocols in the lockfile") }
        XCTAssertTrue(protocols.contains { $0["contentHash"] == .string(c.reference.contentHash) && $0["id"] == .string(c.reference.id) })
    }

    func testATamperedFileIsRefused() throws {
        var text = try String(contentsOf: Repo.url("MoveWell/Protocol/Resources/screenTap.protocol.json"), encoding: .utf8)
        text = text.replacingOccurrences(of: "\"attemptLimitPerTrial\": 3", with: "\"attemptLimitPerTrial\": 9")
        XCTAssertThrowsError(try CompiledProtocol.load(Data(text.utf8))) { error in
            guard case CompiledProtocol.LoadError.hashMismatch = error else { return XCTFail("\(error)") }
        }
    }

    /// The event types compile.py documents are the runtime's.
    func testTheDataDictionaryNamesTheRuntimesEvents() throws {
        let dict = try CanonicalJSON.parse(Data(contentsOf: Repo.url("ProtocolLibrary/build/data-dictionary.json")))
        guard case .object(let events)? = dict["events"] else { return XCTFail("no events") }
        XCTAssertEqual(Set(events.keys), ProtocolEventPayload.types)
    }
}

final class ValidatorTests: XCTestCase {
    func issues(_ change: (inout ProtocolDefinition) -> Void) throws -> [String] {
        var d = try Repo.definition("screenTap")
        change(&d)
        return ProtocolValidator.validate(d).map(\.code)
    }

    func testGraphAndPolicyErrorsAreRejected() throws {
        XCTAssertTrue(try issues { $0.workflow.states.append(.init(id: "orphan")) }.contains("graph"), "unreachable state")
        XCTAssertTrue(try issues { $0.workflow.transitions[2].to = "nowhere" }.contains("graph"), "undeclared target")
        XCTAssertTrue(try issues { $0.workflow.transitions[1].priority = 1 }.contains("determinism"), "overlapping guards without distinct priority")
        XCTAssertTrue(try issues { $0.workflow.transitions[2].guardExpr = .predicate("anything.goes") }.contains("guards"), "unapproved predicate")
        XCTAssertTrue(try issues { $0.workflow.transitions.append(.init(from: "review", on: "trialRecorded", guardExpr: nil, to: "completed")) }.contains("graph"),
                      "no transitions out of terminal states, no loops")
        XCTAssertTrue(try issues { $0.workflow.transitions[6].effects = [] }.contains("timing"), "acquiring without a deadline")
        XCTAssertTrue(try issues { $0.workflow.transitions[10].guardExpr = nil }.contains("result"), "a result published without result.eligible")
        XCTAssertTrue(try issues { $0.publication.claim = .validated }.contains("publication"), "a claim above the evidence")
        XCTAssertTrue(try issues { $0.publication.publicBuild = "scored" }.contains("publication"), "scores where scoring is prohibited")
        XCTAssertTrue(try issues { $0.safety.unknownHandling = "satisfied" }.contains("safety"), "unknown taken as satisfied")
        XCTAssertTrue(try issues { $0.execution.attemptLimitPerTrial = 0 }.contains("execution"), "unbounded retries")
        XCTAssertTrue(try issues { $0.workflow.transitions.append(.init(from: "ready", on: "stopRequested", guardExpr: nil, to: "canceled")) }.contains("events"),
                      "the stop path is the platform's, not a definition's")
        XCTAssertTrue(try issues { _ in }.isEmpty, "the compiled screenTap passes")
    }
}

final class RuntimeTests: XCTestCase {
    var compiled: CompiledProtocol!
    override func setUpWithError() throws { compiled = try Repo.compiled("screenTap") }

    func testBothHandsToACommittedDescriptiveResult() throws {
        let d = Driver(compiled)
        try d.gates()
        try d.hand("right", cue: 100, taps: [(100.2, 100.3), (101, 101.1)])
        try d.hand("left", cue: 200, taps: [(200.5, 200.6)])
        try d.commit()
        XCTAssertEqual(d.state.state, "committed")
        XCTAssertEqual(d.state.trials.map(\.trial), ["right", "left"])
        XCTAssertEqual(d.state.trials.map { $0.taps.count }, [2, 1])
        let pub = ProtocolPublication.decide(compiled.definition, d.state, build: .publicBuild)
        XCTAssertTrue(pub.formal && pub.shown)
        XCTAssertFalse(pub.scored, "scoring is prohibited")
        XCTAssertEqual(pub.claim, .experimental)
    }

    func testUnknownSafetyConditionsCannotBypassEligibility() throws {
        let d = Driver(compiled)
        var c = Dictionary(uniqueKeysWithValues: compiled.definition.safety.requiredConditions.map { ($0, ProtocolConditionValue.satisfied) })
        c[compiled.definition.safety.requiredConditions[0]] = .unknown
        try d.send(.eligibilityEvaluated(conditions: c))
        XCTAssertEqual(d.state.state, "canceled")
        XCTAssertEqual(try d.begin("right").disposition, .rejected("eligibility, instructions and setup come first"))
        // A stop before eligibility does not open a way around it either.
        let e = Driver(compiled)
        try e.send(.stopRequested(reason: "person"))
        try e.send(.cleanupConfirmed)
        XCTAssertEqual(e.state.state, "canceled")
        XCTAssertEqual(try e.begin("right").disposition, .rejected("eligibility, instructions and setup come first"))
    }

    /// T06, T09: stale and repeated events never change the current attempt.
    func testStaleAndRepeatedEventsAreIgnored() throws {
        let d = Driver(compiled)
        try d.gates()
        try d.begin("right")
        let first = d.identity
        try d.start(cue: 10)
        try d.send(.stopRequested(reason: "start again"))
        try d.send(.cleanupConfirmed)
        try d.begin("right")
        XCTAssertNotEqual(d.identity.attemptID, first.attemptID)
        // The old attempt's late Go and timer.
        XCTAssertEqual(try d.send(.cueDelivered(source: "speechStarted"), producer: "speech", at: 11, identity: first).disposition, .ignored("another attempt"))
        XCTAssertEqual(try d.send(.deadlineReached, producer: "timer", identity: first).disposition, .ignored("another attempt"))
        XCTAssertEqual(d.state.state, "ready")
        // A repeated producer sequence, and another session.
        try d.start(cue: 20)
        let before = d.state
        XCTAssertEqual(try d.send(.touchDown(x: 1, y: 1), producer: "touch", at: 21, sequence: 1).disposition, .accepted)
        XCTAssertEqual(try d.send(.touchDown(x: 1, y: 1), producer: "touch", at: 21, sequence: 1).disposition, .ignored("repeated or out of order for touch"))
        var other = d.identity
        other.sessionID = fixedUUID(99)
        XCTAssertEqual(try d.send(.touchUp, producer: "touch2", at: 22, identity: other).disposition, .rejected("another session or instance"))
        XCTAssertEqual(d.state.attemptsByTrial, before.attemptsByTrial)
    }

    /// T07: the window is locked at the cue; samples count by their own time; a late timer does not lengthen it.
    func testTheWindowIsLockedAtTheCue() throws {
        let d = Driver(compiled)
        try d.gates()
        try d.begin("right")
        try d.start(cue: 100)
        try d.tap(99.5, 99.6)                    // before the cue
        try d.tap(100, 100.1)                    // at the cue
        try d.tap(129.9, 130.4)                  // lifts after the end
        try d.tap(130, 130.1)                    // exactly at the end
        try d.tap(130.01, 130.1)                 // after the end, before the timer
        XCTAssertEqual(try d.send(.touchDown(x: 0, y: 0), producer: "touch", at: 5, domain: "wallUTC").disposition, .ignored("not on the acquisition clock"))
        try d.send(.deadlineReached, producer: "timer", at: 135, cause: .scheduleDeadline)
        try d.tap(135, 135.1)                    // the timer was late: still outside
        XCTAssertEqual(d.state.taps.count, 3)
        XCTAssertEqual(d.state.lateTouches, 1, "after the window, before the timer; one after the timer belongs to no attempt")
        XCTAssertEqual(d.state.deadline, 130)
        XCTAssertGreaterThan(d.state.taps[1].up, 30)
    }

    func testStopsAndInterruptionsNeverBecomeACompletedResult() throws {
        let d = Driver(compiled)
        try d.gates()
        try d.begin("right")
        try d.start(cue: 0)
        try d.tap(1, 1.1)
        let stop = try d.send(.stopRequested(reason: "person"))
        XCTAssertEqual(stop.effects.map(\.kind), [.stopAcquisition, .releaseResources], "devices stop first")
        XCTAssertTrue(d.state.invalidated)
        XCTAssertEqual(try d.send(.deadlineReached, producer: "timer", cause: .scheduleDeadline).disposition, .ignored("deadlineReached not expected in stopping"))
        try d.send(.cleanupConfirmed)
        XCTAssertEqual(d.state.state, "canceled")
        XCTAssertEqual(d.state.trials.last?.outcome, "canceled")
        XCTAssertEqual(d.state.trials.last?.taps, [], "a stopped attempt keeps no result")
        try d.begin("right")
        try d.start(cue: 50)
        try d.send(.safetyInterruption(reason: "left the app"))
        try d.send(.cleanupConfirmed)
        XCTAssertEqual(d.state.state, "interrupted")
        try d.begin("right")
        try d.send(.stopRequested(reason: "again"))
        try d.send(.cleanupConfirmed)
        XCTAssertEqual(try d.begin("right").disposition, .rejected("attempt limit for right"), "bounded retries")
        XCTAssertFalse(ProtocolPublication.decide(compiled.definition, d.state, build: .research).formal)
    }

    /// T16: an execution stays pinned to its definition.
    func testAnotherDefinitionIsNeverSubstituted() throws {
        let d = Driver(compiled)
        try d.gates()
        var changed = compiled.definition
        // Any version other than the compiled one (which has moved on from 0.1.0 before, and will again).
        changed.version = compiled.definition.version == "9.9.9" ? "9.9.8" : "9.9.9"
        XCTAssertNotEqual(changed.version, compiled.definition.version)
        let other = try CompiledProtocol.make(changed)
        let e = d.envelope(.startRequested, producer: "ui", at: 0)
        XCTAssertThrowsError(try ProtocolRuntime.reduce(d.state, e, using: other)) { error in
            guard case ProtocolRuntimeError.definitionMismatch = error else { return XCTFail("\(error)") }
        }
    }

    /// T17: the same events give the same state, twice, with no side effect (effects are returned, not run).
    func testReplayIsDeterministicAndRunsNothing() throws {
        let d = Driver(compiled)
        try d.gates()
        try d.hand("right", cue: 100, taps: [(100.2, 100.3)])
        let start = ProtocolRuntime.start(compiled, identity: Driver(compiled).identity)
        let a = try ProtocolRuntime.replay(d.log, from: start, using: compiled)
        let b = try ProtocolRuntime.replay(d.log, from: start, using: compiled)
        XCTAssertEqual(a.state, b.state)
        XCTAssertEqual(a.state, d.state)
        XCTAssertEqual(a.reductions.flatMap(\.effects), b.reductions.flatMap(\.effects))
    }
}

final class JournalTests: XCTestCase {
    var compiled: CompiledProtocol!
    override func setUpWithError() throws { compiled = try Repo.compiled("screenTap") }

    func testAnEventIsJournaledBeforeItsEffectsGoOut() throws {
        let store = MemoryJournalStore()
        let d = Driver(compiled, store: store)
        try d.gates()
        try d.begin("right")
        store.failAfter = store.stored.count
        let before = d.state
        XCTAssertThrowsError(try d.send(.startRequested))
        XCTAssertEqual(d.state, before, "a journal that cannot be written: the state does not advance")
        XCTAssertNil(d.effects[.requestDevices], "and no effect is dispatched")
    }

    func testRecoveryReplaysAndChecksEveryState() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("journal-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: file) }
        let store = FileJournalStore(url: file)
        let d = Driver(compiled, store: store)
        try d.gates()
        try d.hand("right", cue: 1, taps: [(1.5, 1.6)])
        // A torn last line (terminated mid-write) is not an entry.
        let h = try FileHandle(forWritingTo: file); try h.seekToEnd(); try h.write(contentsOf: Data(#"{"revision":99,"ev"#.utf8)); try h.close()
        let recovered = try ProtocolExecution.recover(compiled: compiled, identity: Driver(compiled).identity, store: store)
        XCTAssertEqual(recovered.state, d.state)
        // A recorded state that replay does not reproduce is a determinism failure.
        var entries = try MemoryJournalStore(store.entries()).entries()
        entries[2].stateHash = ContentDigest.sha256Hex(Data("other".utf8))
        XCTAssertThrowsError(try ProtocolExecution.recover(compiled: compiled, identity: Driver(compiled).identity, store: MemoryJournalStore(entries)))
    }

    /// T10: terminated after each journal write, launched twice: an attempt under way is interrupted (never resumed,
    /// no physical effect again), a result being saved is saved once, the second launch changes nothing.
    func testTerminationAtEveryCommitBoundary() throws {
        let full = MemoryJournalStore()
        let run = Driver(compiled, store: full)
        try run.gates()
        try run.hand("right", cue: 1, taps: [(1.5, 1.6)])
        try run.hand("left", cue: 40, taps: [(40.5, 40.6)])
        try run.commit()
        let all = full.stored
        for k in 0...all.count {
            let store = MemoryJournalStore(Array(all.prefix(k)))
            var saved: Set<String> = []
            if k == all.count { saved.insert(run.identity.instanceID.uuidString) }          // committed: saved before
            var physical: [EffectKind] = []
            for _ in 0..<2 {                                                               // two launches
                let e = try ProtocolExecution.recover(compiled: compiled, identity: Driver(compiled).identity, store: store)
                let plan = e.reconciliation()
                physical += plan.reissue.map(\.kind).filter(\.physical)
                var seq: UInt64 = (e.state.producerHighWater["recovery"] ?? 0)
                for p in plan.events {
                    seq += 1
                    try e.submit(ProtocolEventEnvelope(id: fixedUUID(5000 + seq), identity: e.state.identity, producerID: "recovery",
                                                       producerSequence: seq, time: ProtocolEventTime("hostUptime", 0), payload: p))
                }
                for effect in plan.reissue where effect.kind == .publishResult {
                    saved.insert(e.state.identity.instanceID.uuidString)                   // idempotent by its key
                    seq += 1
                    try e.submit(ProtocolEventEnvelope(id: fixedUUID(6000 + seq), identity: e.state.identity, producerID: "recovery",
                                                       producerSequence: seq, causationEffectID: effect.id, time: ProtocolEventTime("hostUptime", 0),
                                                       payload: .resultCommitted(receipt: e.state.identity.instanceID.uuidString)))
                }
            }
            let final = try ProtocolExecution.recover(compiled: compiled, identity: Driver(compiled).identity, store: store)
            XCTAssertTrue(physical.isEmpty, "after \(k) writes: no physical effect again")
            XCTAssertEqual(final.reconciliation(), .init(events: [], reissue: []), "after \(k) writes: the second launch leaves nothing to do")
            let here = compiled.definition.workflow.state(final.state.state)
            XCTAssertNil(here?.physical, "after \(k) writes: no acquisition resumed (\(final.state.state))")
            XCTAssertLessThanOrEqual(saved.count, 1, "after \(k) writes: one result at most")
            if final.state.state == "committed" { XCTAssertEqual(saved.count, 1) }
        }
    }

    func testTheManifestKeepsPlanAndObservationApart() throws {
        let planned = ExecutionManifest.planned(compiled)
        XCTAssertEqual(planned.protocolRef, compiled.reference)
        XCTAssertEqual(planned.runtimeVersion, ProtocolRuntime.version)
        let m = ExecutionManifest(planned: planned, observed: .init(mode: "selfDirectedSeated", device: "iPhone15,2", os: "iOS 27.2", app: "1.0",
                                                                   timeDomain: "touchHostUptime", cueSource: "beepPlayed"))
        XCTAssertEqual(m.deviations, ["cue beepPlayed, planned speechStarted"], "a fallback is visible, not rewritten")
    }
}
