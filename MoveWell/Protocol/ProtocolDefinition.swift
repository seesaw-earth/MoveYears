// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// A compiled protocol definition (schema 1.0.0, PROTOCOL_SCHEMA.md): what a protocol is, who and what it is for,
// how it runs, what keeps it safe, what it measures, how it is shown and what may be claimed of its results. Authored
// as YAML in ProtocolLibrary/, compiled at build time (ProtocolLibrary/compile.py: schema, references, hashes) into
// immutable JSON in MoveWell/Protocol/Resources, and checked again when loaded (ProtocolValidator: the graph, the
// guards, the safety rules). Data, not code: no expressions from outside, only the enumerated effects and approved
// predicates below. Foundation only.

import Foundation

/// A stable namespaced ID, an immutable version and the content hash of the compiled definition.
public struct ProtocolReference: Codable, Hashable, Sendable {
    public var id: String
    public var version: String
    public var contentHash: String
    public init(id: String, version: String, contentHash: String) {
        self.id = id
        self.version = version
        self.contentHash = contentHash
    }
}

/// "name@1.2.3": a versioned reference to a registry entry (a measurement, a rule, a policy, a workflow).
public struct VersionedRef: Codable, Hashable, Sendable, CustomStringConvertible {
    public var ref: String
    public var name: String { String(ref.split(separator: "@").first ?? "") }
    public var version: String { ref.split(separator: "@").count == 2 ? String(ref.split(separator: "@")[1]) : "" }
    public var description: String { ref }
    public init(_ ref: String) { self.ref = ref }
}

public struct ProtocolDefinition: Codable, Equatable, Sendable {
    public static let schemaVersion = "1.0.0"

    public var schemaVersion: String
    public var id: String
    public var version: String
    /// Evidence status of the protocol as implemented here: experimental, confirmed (verified against its source by
    /// review) or validated (with analytical and intended-use evidence). Publication may not claim more.
    public var status: EvidenceStatus
    public var title: String
    public var source: Source
    public var intendedUse: [String]
    public var population: String
    public var execution: Execution
    public var acquisition: Acquisition
    public var safety: Safety
    public var measurements: [VersionedRef]
    public var qualityGates: [VersionedRef]
    public var resultPolicy: ResultPolicy
    public var presentation: Presentation
    public var compatibility: Compatibility
    public var publication: Publication
    public var workflow: Workflow
    /// The registry entries and assets it was compiled against, with their hashes (the lockfile has the same).
    public var dependencies: [Dependency]

    public enum EvidenceStatus: String, Codable, Sendable, Comparable {
        case experimental, confirmed, validated
        private var rank: Int { [.experimental: 0, .confirmed: 1, .validated: 2][self]! }
        public static func < (a: Self, b: Self) -> Bool { a.rank < b.rank }
    }

    public struct Source: Codable, Equatable, Sendable {
        /// Where the existing behaviour lives in this repository.
        public var implementation: String
        public var measurement: String?
        /// existingDescriptiveTask, standardTest, digitalAdaptation …
        public var relationship: String
        /// The published method it follows or adapts, and the revision of this app's version of it.
        public var reference: String
        public var revision: String
        /// How the digital version differs from the source method.
        public var digitalAdaptation: String
    }

    public struct TrialSpec: Codable, Equatable, Sendable {
        public var id: String
        public var hand: String?
    }

    public struct Execution: Codable, Equatable, Sendable {
        public var modes: [String]
        public var requiredCapabilities: [String]
        /// The trials in order (the hands, for the touchscreen tests).
        public var trials: [TrialSpec]
        public var nominalDurationMs: Int
        /// What an interruption does: invalidateCurrentAttempt (the only one so far).
        public var interruptionPolicy: String
        /// Attempts per trial, retries included (bounded).
        public var attemptLimitPerTrial: Int
    }

    public struct Acquisition: Codable, Equatable, Sendable {
        /// The clock samples and the cue are on (TimeDomain names).
        public var timeDomain: String
        public var cue: Cue
        public var window: Window
        public var preserveRawEvents: Bool
        /// freezePerAttempt: the targets and area are fixed when an attempt starts.
        public var geometry: String
    }

    public struct Cue: Codable, Equatable, Sendable {
        /// What the cue's time is (speechStarted …) and whether it is a measured onset or a labelled proxy.
        public var source: String
        public var kind: String
    }

    public struct Window: Codable, Equatable, Sendable {
        /// The window starts at the cue and lasts this long.
        public var lengthMs: Int
        /// Which samples belong to it: touchDownClosed — a touch counts when it comes down in [cue, cue + length].
        public var inclusion: String
    }

    public struct Safety: Codable, Equatable, Sendable {
        /// Conditions that must be satisfied before the first attempt (eligibilityEvaluated).
        public var requiredConditions: [String]
        /// What an unknown condition counts as: notSatisfied (the only value allowed).
        public var unknownHandling: String
        /// The platform policy no definition can switch off (stop from any state, …).
        public var platformPolicy: VersionedRef
    }

    public struct ResultPolicy: Codable, Equatable, Sendable {
        /// prohibited | allowed: whether a standard score may be derived.
        public var clinicalScoring: String
        /// What a result without its raw evidence is: incompleteEvidence.
        public var missingTrace: String
        public var preserveExperimentalStatus: Bool
    }

    public struct Presentation: Codable, Equatable, Sendable {
        /// The semantic revision of the instructions (acknowledged before setup).
        public var instructionRevision: String
        /// The app's localization keys of the instructions (checked against Localizable.xcstrings when compiled).
        public var instructionKeys: [String]
    }

    public struct Compatibility: Codable, Equatable, Sendable {
        public var acquisition: Comparability
        public var measurement: Comparability
        public var scoring: Comparability
        public var longitudinal: Comparability
        public var notes: String
    }

    public enum Comparability: String, Codable, Sendable {
        case equivalent, conditionallyComparable, bridgeValidationRequired, notComparable, unknown, notApplicable
    }

    public struct Publication: Codable, Equatable, Sendable {
        /// The most that may be said of a result: experimental | confirmed | validated (never above `status`).
        public var claim: EvidenceStatus
        /// hidden | descriptiveOnly | scored, in the public and the research build.
        public var publicBuild: String
        public var researchBuild: String
    }

    public struct Dependency: Codable, Equatable, Sendable {
        public var ref: String
        public var contentHash: String
    }

}

// MARK: workflow

public struct Workflow: Codable, Equatable, Sendable {
    public var id: String
    public var version: String
    public var initial: String
    public var states: [StateSpec]
    public var transitions: [Transition]

    public struct StateSpec: Codable, Equatable, Sendable {
        public var id: String
        /// An attempt starts here (attemptBegan).
        public var attemptEntry: Bool?
        /// Samples are taken here (inside the timing window).
        public var acceptsSamples: Bool?
        /// Lifts of touches that came down in the window are still taken here.
        public var acceptsLifts: Bool?
        /// A physical acquisition is under way (devices, cue, timer): never resumed after a relaunch.
        public var physical: Bool?
        /// The stop path's state (exactly one).
        public var stopping: Bool?
        /// Where an attempt ends: completed | interrupted | canceled; an instance ends at committed.
        public var terminal: String?
    }

    public struct Transition: Codable, Equatable, Sendable {
        public var from: String
        public var on: String
        public var guardExpr: GuardExpression?
        public var to: String
        public var effects: [EffectKind]?
        /// Needed when several transitions share a state and an event: the highest that passes is taken.
        public var priority: Int?

        enum CodingKeys: String, CodingKey { case from, on, guardExpr = "guard", to, effects, priority }
    }

    public func state(_ id: String) -> StateSpec? { states.first { $0.id == id } }
}

/// The bounded guard grammar: all, any, not, approved named predicates and typed integer comparisons of named facts.
public indirect enum GuardExpression: Codable, Equatable, Sendable {
    case all([GuardExpression])
    case any([GuardExpression])
    case not(GuardExpression)
    case predicate(String)
    case compare(fact: String, op: CompareOp, value: Int)

    public enum CompareOp: String, Codable, Sendable { case eq, ne, lt, le, gt, ge }

    private enum Key: String, CodingKey { case all, any, not, predicate, compare }
    private struct Comparison: Codable { var fact: String; var op: CompareOp; var value: Int }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        guard c.allKeys.count == 1, let key = c.allKeys.first else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "a guard has exactly one of all, any, not, predicate, compare"))
        }
        switch key {
        case .all: self = .all(try c.decode([GuardExpression].self, forKey: .all))
        case .any: self = .any(try c.decode([GuardExpression].self, forKey: .any))
        case .not: self = .not(try c.decode(GuardExpression.self, forKey: .not))
        case .predicate: self = .predicate(try c.decode(String.self, forKey: .predicate))
        case .compare:
            let x = try c.decode(Comparison.self, forKey: .compare)
            self = .compare(fact: x.fact, op: x.op, value: x.value)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        switch self {
        case .all(let g): try c.encode(g, forKey: .all)
        case .any(let g): try c.encode(g, forKey: .any)
        case .not(let g): try c.encode(g, forKey: .not)
        case .predicate(let p): try c.encode(p, forKey: .predicate)
        case .compare(let f, let op, let v): try c.encode(Comparison(fact: f, op: op, value: v), forKey: .compare)
        }
    }

    /// Every predicate and fact the expression names.
    public var names: (predicates: [String], facts: [String]) {
        switch self {
        case .all(let g), .any(let g):
            let parts = g.map(\.names)
            return (parts.flatMap(\.predicates), parts.flatMap(\.facts))
        case .not(let g): return g.names
        case .predicate(let p): return ([p], [])
        case .compare(let f, _, _): return ([], [f])
        }
    }
}

/// The effects a runtime may ask its adapters for: enumerated, nothing else.
public enum EffectKind: String, Codable, Sendable, CaseIterable {
    /// Prepare the devices of an attempt (touch surface, speech, camera).
    case requestDevices
    /// Deliver the start cue (speak "Go", play a beep).
    case deliverCue
    /// Schedule the end of the timing window.
    case scheduleDeadline
    /// Stop acquiring at once (before anything waits for the disk).
    case stopAcquisition
    /// Release devices and leases.
    case releaseResources
    /// Write the raw evidence (traces) and return its manifest.
    case commitArtifacts
    /// Save the result (idempotent: its key is the attempt or instance).
    case publishResult

    /// Effects with a physical side effect: never repeated or resumed after a relaunch.
    public var physical: Bool { [.requestDevices, .deliverCue, .scheduleDeadline].contains(self) }
}
