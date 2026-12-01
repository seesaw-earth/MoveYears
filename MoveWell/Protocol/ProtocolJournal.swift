// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// The write-ahead journal of one protocol execution, and what happens after a relaunch (PROTOCOL_RUNTIME.md §4).
//
//   - An accepted event is written — with the hash of the state it leads to and the effects it asks for — before any
//     of those effects is dispatched. If the write fails, the event is not taken: the state does not advance and no
//     effect goes out. Ignored and rejected events go to a separate, bounded diagnostic list, never into the journal.
//   - Recovery replays the journal through the reducer and checks every state hash on the way (a different state is a
//     determinism failure, not something to carry on from). Replay runs no effect.
//   - Then reconciliation, by rule: a physical acquisition under way (devices, cue, window) is never resumed or
//     repeated — the attempt is interrupted (safetyInterruption "relaunch", then cleanupConfirmed), and the person
//     starts a new attempt. A result being saved is the only effect sent again, because saving is idempotent (its key
//     is the instance). A crash while recording and a crash after the result was saved end differently: the first is
//     an interrupted attempt, the second is already committed and needs nothing.
// Foundation only.

import Foundation

public struct ProtocolJournalEntry: Codable, Equatable, Sendable {
    public var revision: UInt64
    public var event: ProtocolEventEnvelope
    public var stateHash: String
    public var effects: [ProtocolEffect]
}

public protocol ProtocolJournalStore: AnyObject {
    /// Durable before it returns.
    func append(_ entry: ProtocolJournalEntry) throws
    func entries() throws -> [ProtocolJournalEntry]
}

/// The journal in memory (tests, replay).
public final class MemoryJournalStore: ProtocolJournalStore {
    public private(set) var stored: [ProtocolJournalEntry] = []
    /// Fails every append from this count on (a disk that stopped working, an app that was terminated).
    public var failAfter: Int?
    public struct Failed: Error {}
    public init(_ entries: [ProtocolJournalEntry] = []) { stored = entries }
    public func append(_ entry: ProtocolJournalEntry) throws {
        if let n = failAfter, stored.count >= n { throw Failed() }
        stored.append(entry)
    }
    public func entries() throws -> [ProtocolJournalEntry] { stored }
}

/// The journal as a file of JSON lines, each written and synchronized before the next step. A torn last line (the
/// app ended mid-write) is not an entry; anything else unreadable is an error.
public final class FileJournalStore: ProtocolJournalStore {
    public let url: URL
    public init(url: URL) { self.url = url }

    public func append(_ entry: ProtocolJournalEntry) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        var line = try e.encode(entry)
        line.append(0x0A)
        if !FileManager.default.fileExists(atPath: url.path) {
            guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        }
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        try h.seekToEnd()
        try h.write(contentsOf: line)
        try h.synchronize()
    }

    public func entries() throws -> [ProtocolJournalEntry] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        var lines = data.split(separator: 0x0A, omittingEmptySubsequences: false).map { Data($0) }
        let torn = data.last != 0x0A
        if torn { lines.removeLast() }                            // never completed: not an entry
        return try lines.filter { !$0.isEmpty }.map { try JSONDecoder().decode(ProtocolJournalEntry.self, from: $0) }
    }
}

/// A protocol execution with its journal: the only way events reach the reducer in the app.
public final class ProtocolExecution {
    public let compiled: CompiledProtocol
    public let store: ProtocolJournalStore
    public private(set) var state: ProtocolRuntimeState
    /// Ignored and rejected events, newest last (bounded; never part of the formal state).
    public private(set) var diagnostics: [String] = []
    public static let diagnosticsLimit = 64

    public init(compiled: CompiledProtocol, identity: ExecutionIdentity, store: ProtocolJournalStore) {
        self.compiled = compiled
        self.store = store
        state = ProtocolRuntime.start(compiled, identity: identity)
    }

    private init(compiled: CompiledProtocol, store: ProtocolJournalStore, state: ProtocolRuntimeState) {
        self.compiled = compiled
        self.store = store
        self.state = state
    }

    /// Reduces the event; an accepted one is journaled first, and only then are its effects returned for dispatch.
    @discardableResult
    public func submit(_ event: ProtocolEventEnvelope) throws -> ProtocolReduction {
        let r = try ProtocolRuntime.reduce(state, event, using: compiled)
        guard r.disposition == .accepted else {
            diagnostics.append("\(event.payload.type) from \(event.producerID)#\(event.producerSequence): \(r.disposition)")
            if diagnostics.count > Self.diagnosticsLimit { diagnostics.removeFirst(diagnostics.count - Self.diagnosticsLimit) }
            return r
        }
        try store.append(ProtocolJournalEntry(revision: r.state.revision, event: event, stateHash: Self.hash(r.state), effects: r.effects))
        state = r.state
        return r
    }

    public static func hash(_ s: ProtocolRuntimeState) -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return ContentDigest.sha256Hex((try? e.encode(s)) ?? Data())
    }

    public enum RecoveryError: Error, Equatable {
        /// Replaying the journal did not give the state it recorded.
        case determinism(revision: UInt64)
        case notAccepted(revision: UInt64)
    }

    /// Rebuilds the execution from its journal (no effect runs), checking every recorded state.
    public static func recover(compiled: CompiledProtocol, identity: ExecutionIdentity, store: ProtocolJournalStore) throws -> ProtocolExecution {
        var s = ProtocolRuntime.start(compiled, identity: identity)
        for entry in try store.entries() {
            let r = try ProtocolRuntime.reduce(s, entry.event, using: compiled)
            guard r.disposition == .accepted else { throw RecoveryError.notAccepted(revision: entry.revision) }
            guard hash(r.state) == entry.stateHash, r.effects == entry.effects, r.state.revision == entry.revision else {
                throw RecoveryError.determinism(revision: entry.revision)
            }
            s = r.state
        }
        return ProtocolExecution(compiled: compiled, store: store, state: s)
    }

    /// What to do after a relaunch (never a physical effect again).
    public struct Reconciliation: Equatable, Sendable {
        /// Events to submit, as the "recovery" producer, in order.
        public var events: [ProtocolEventPayload]
        /// Effects to send again: only results being saved (idempotent).
        public var reissue: [ProtocolEffect]
    }

    public func reconciliation() -> Reconciliation {
        let wf = compiled.definition.workflow
        guard let here = wf.state(state.state) else { return Reconciliation(events: [], reissue: []) }
        if here.stopping == true { return Reconciliation(events: [.cleanupConfirmed], reissue: []) }
        // An attempt under way — devices asked for, the cue, the window, the lift after it — is never resumed.
        if here.physical == true || here.acceptsLifts == true || (here.terminal == nil && state.pendingEffects.contains { $0.kind.physical }) {
            return Reconciliation(events: [.safetyInterruption(reason: "relaunch"), .cleanupConfirmed], reissue: [])
        }
        return Reconciliation(events: [], reissue: state.pendingEffects.filter { $0.kind == .publishResult })
    }
}
