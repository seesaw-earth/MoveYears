// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// What may be shown of a protocol's result, and the manifest of how it was run (PROTOCOL_RUNTIME.md §5, plan §7.2–7.3).
//
// Publication is decided here, for every route a result can take (screens, summaries, exports, FHIR), not by each
// view: a result is formal only when its instance was committed with every trial completed and nothing invalidated;
// its claim is never above the definition's evidence status; a score only where the definition allows scoring, the
// build's policy says "scored", and the protocol is at least confirmed. A reviewed estimate does not become validated
// by being confirmed.
//
// The manifest separates what was planned (the compiled definition and everything it pinned) from what was observed
// (mode, device, clock, cue source, fallbacks): a fallback is visible, never rewritten into the plan. Its fingerprints
// do not by themselves make two runs comparable — the definition's compatibility block says that.
// Foundation only.

import Foundation

public enum ProtocolPublication {
    public enum Build: String, Sendable { case publicBuild, research }

    public struct Decision: Equatable, Sendable {
        /// The result is formal (committed, complete, not invalidated).
        public var formal: Bool
        /// It may be shown at all in this build.
        public var shown: Bool
        /// A standard score may be derived and shown.
        public var scored: Bool
        /// What may be said of it.
        public var claim: ProtocolDefinition.EvidenceStatus
        public var reasons: [String]
    }

    public static func decide(_ d: ProtocolDefinition, _ s: ProtocolRuntimeState, build: Build) -> Decision {
        var reasons: [String] = []
        let complete = d.execution.trials.allSatisfy { spec in s.trials.contains { $0.trial == spec.id && $0.outcome == "completed" } }
        let committed = d.workflow.state(s.state)?.terminal == "committed" && s.receipt != nil
        if !committed { reasons.append("not committed") }
        if !complete { reasons.append("a trial is not complete") }
        if s.invalidated { reasons.append("invalidated by a stop or interruption") }
        if s.manifest == nil { reasons.append("no raw evidence") }
        let formal = committed && complete && !s.invalidated && s.manifest != nil
        let policy = build == .publicBuild ? d.publication.publicBuild : d.publication.researchBuild
        if policy == "hidden" { reasons.append("hidden in this build") }
        let shown = formal && policy != "hidden"
        let mayScore = d.resultPolicy.clinicalScoring == "allowed" && policy == "scored" && d.status >= .confirmed
        if !mayScore { reasons.append("not scored (\(d.resultPolicy.clinicalScoring), \(policy), \(d.status.rawValue))") }
        return Decision(formal: formal, shown: shown, scored: shown && mayScore, claim: min(d.publication.claim, d.status), reasons: reasons)
    }
}

public struct ExecutionManifest: Codable, Equatable, Sendable {
    public struct Planned: Codable, Equatable, Sendable {
        public var protocolRef: ProtocolReference
        public var schemaVersion: String
        public var runtimeVersion: String
        public var platformPolicy: String
        public var measurements: [String]
        public var qualityGates: [String]
        public var instructionRevision: String
        public var sourceRevision: String
        public var timeDomain: String
        public var cue: ProtocolDefinition.Cue
        public var dependencies: [ProtocolDefinition.Dependency]
    }

    public struct Observed: Codable, Equatable, Sendable {
        public var mode: String
        public var device: String
        public var os: String
        public var app: String
        /// The area the attempt was frozen with (points), if any.
        public var area: String?
        public var timeDomain: String
        public var cueSource: String
        /// Anything that ran differently from the plan (a fallback, a missing capability), in words.
        public var deviations: [String]
        public init(mode: String, device: String, os: String, app: String, area: String? = nil, timeDomain: String,
                    cueSource: String, deviations: [String] = []) {
            self.mode = mode
            self.device = device
            self.os = os
            self.app = app
            self.area = area
            self.timeDomain = timeDomain
            self.cueSource = cueSource
            self.deviations = deviations
        }
    }

    public var planned: Planned
    public var observed: Observed

    public static func planned(_ c: CompiledProtocol) -> Planned {
        let d = c.definition
        return Planned(protocolRef: c.reference, schemaVersion: d.schemaVersion, runtimeVersion: ProtocolRuntime.version,
                       platformPolicy: d.safety.platformPolicy.ref, measurements: d.measurements.map(\.ref),
                       qualityGates: d.qualityGates.map(\.ref), instructionRevision: d.presentation.instructionRevision,
                       sourceRevision: d.source.revision, timeDomain: d.acquisition.timeDomain, cue: d.acquisition.cue,
                       dependencies: d.dependencies)
    }

    /// The observed run differs from the plan where the clock or the cue differ (recorded, not hidden).
    public var deviations: [String] {
        var out = observed.deviations
        if observed.timeDomain != planned.timeDomain { out.append("time domain \(observed.timeDomain), planned \(planned.timeDomain)") }
        if observed.cueSource != planned.cue.source { out.append("cue \(observed.cueSource), planned \(planned.cue.source)") }
        return out
    }
}
