// MoveWell — Copyright (C) 2026 Ziqing Shi
// SPDX-License-Identifier: AGPL-3.0-only
//
// A compiled protocol, loaded and checked: the content hash recomputed over the canonical bytes of the definition
// (never over a field holding its own hash), then the semantic gates (ProtocolValidator) — the same code in the app,
// in `swift test` and in Checks/linux, so a definition that fails here never runs. ProtocolLibrary/compile.py has
// already checked the JSON Schema and resolved every reference; this checks what a schema cannot: the graph, the
// guards, the safety rules and the publication policy. Integrity only: a hash is not a publisher's signature.
// Foundation only.

import Foundation

public struct CompiledProtocol: Equatable, Sendable {
    public static let format = "movewell.protocol/1"
    public let definition: ProtocolDefinition
    public let reference: ProtocolReference

    public enum LoadError: Error, Equatable, CustomStringConvertible {
        case notJSON(String)
        case format(String)
        case hashMismatch(declared: String, actual: String)
        case undecodable(String)
        case invalid([ProtocolValidator.Issue])

        public var description: String {
            switch self {
            case .notJSON(let why): return "not restricted JSON: \(why)"
            case .format(let why): return "not a compiled protocol: \(why)"
            case .hashMismatch(let d, let a): return "content hash \(a) is not the declared \(d)"
            case .undecodable(let why): return "definition does not decode: \(why)"
            case .invalid(let issues): return "invalid: " + issues.map(\.description).joined(separator: "; ")
            }
        }
    }

    /// Reads a compiled file: { "format", "contentHash", "definition" }.
    public static func load(_ data: Data) throws -> CompiledProtocol {
        let root: JSONValue
        do { root = try CanonicalJSON.parse(data) } catch { throw LoadError.notJSON("\(error)") }
        guard case .object(let top) = root, Set(top.keys) == ["format", "contentHash", "definition"] else {
            throw LoadError.format("expected exactly format, contentHash, definition")
        }
        guard top["format"] == .string(format) else { throw LoadError.format("format is not \(format)") }
        guard case .string(let declared)? = top["contentHash"], let body = top["definition"] else { throw LoadError.format("no content hash") }
        let canonical = CanonicalJSON.serialize(body)
        let actual = ContentDigest.sha256Hex(canonical)
        guard actual == declared else { throw LoadError.hashMismatch(declared: declared, actual: actual) }
        let definition: ProtocolDefinition
        do { definition = try JSONDecoder().decode(ProtocolDefinition.self, from: canonical) } catch { throw LoadError.undecodable("\(error)") }
        let issues = ProtocolValidator.validate(definition)
        guard issues.isEmpty else { throw LoadError.invalid(issues) }
        return CompiledProtocol(definition: definition, reference: ProtocolReference(id: definition.id, version: definition.version, contentHash: actual))
    }

    /// For tests: a definition checked but not read from a file (its hash computed the same way).
    public static func make(_ definition: ProtocolDefinition) throws -> CompiledProtocol {
        let data = try JSONEncoder().encode(definition)
        let canonical = CanonicalJSON.serialize(try CanonicalJSON.parse(data))
        let issues = ProtocolValidator.validate(definition)
        guard issues.isEmpty else { throw LoadError.invalid(issues) }
        return CompiledProtocol(definition: definition,
                                reference: ProtocolReference(id: definition.id, version: definition.version, contentHash: ContentDigest.sha256Hex(canonical)))
    }
}

public enum ProtocolValidator {
    public struct Issue: Equatable, Sendable, CustomStringConvertible {
        public var code: String
        public var message: String
        public var description: String { "\(code): \(message)" }
    }

    /// The approved named predicates (ProtocolRuntime.evaluate).
    public static let predicates: Set<String> = [
        "eligibility.requiredSatisfied", "instructions.revisionMatches", "setup.capabilitiesAvailable", "attempt.current", "attempt.begun",
        "effect.requestDevices", "effect.deliverCue", "effect.scheduleDeadline", "effect.commitArtifacts", "effect.publishResult",
        "cue.timestampValid", "trials.allComplete", "artifacts.manifestPresent", "result.eligible", "result.receiptMatches"]
    public static let facts: Set<String> = ["attempt.number", "trials.completed", "taps.count"]
    public static let timeDomains: Set<String> = ["touchHostUptime", "hostUptime", "videoPTS", "audioHostTime"]
    public static let inclusions: Set<String> = ["touchDownClosed"]
    public static let terminals: Set<String> = ["completed", "interrupted", "canceled", "committed"]

    public static func validate(_ d: ProtocolDefinition) -> [Issue] {
        var out: [Issue] = []
        func issue(_ code: String, _ message: String) { out.append(Issue(code: code, message: message)) }

        // Identity
        if d.schemaVersion != ProtocolDefinition.schemaVersion { issue("schema", "schema version \(d.schemaVersion) is not \(ProtocolDefinition.schemaVersion)") }
        let idParts = d.id.split(separator: ".", omittingEmptySubsequences: false)
        if idParts.count < 3 || !idParts.allSatisfy({ $0.first?.isLetter == true && $0.allSatisfy { $0.isLetter || $0.isNumber } }) {
            issue("identity", "id \(d.id) is not namespaced (three or more dot-separated names)")
        }
        if !isSemver(d.version) { issue("identity", "version \(d.version) is not MAJOR.MINOR.PATCH") }

        // Claims never exceed evidence; a prohibited score is never published.
        if d.publication.claim > d.status { issue("publication", "claims \(d.publication.claim.rawValue) for a protocol that is \(d.status.rawValue)") }
        if d.status == .experimental && !d.resultPolicy.preserveExperimentalStatus { issue("publication", "an experimental protocol must keep its results experimental") }
        if d.resultPolicy.clinicalScoring == "prohibited" && (d.publication.publicBuild == "scored" || d.publication.researchBuild == "scored") {
            issue("publication", "scoring is prohibited but a build publishes scores")
        }
        for b in [d.publication.publicBuild, d.publication.researchBuild] where !["hidden", "descriptiveOnly", "scored"].contains(b) {
            issue("publication", "unknown build policy \(b)")
        }
        if !["prohibited", "allowed"].contains(d.resultPolicy.clinicalScoring) { issue("result", "clinicalScoring is prohibited or allowed") }
        if d.resultPolicy.missingTrace != "incompleteEvidence" { issue("result", "a result without its raw evidence is incomplete evidence") }

        // Safety: unknown is never satisfied; the platform policy is the runtime's own.
        if d.safety.unknownHandling != "notSatisfied" { issue("safety", "unknown conditions must count as not satisfied") }
        if d.safety.platformPolicy.ref != ProtocolRuntime.platformPolicy { issue("safety", "platform policy \(d.safety.platformPolicy) is not \(ProtocolRuntime.platformPolicy)") }

        // Execution and acquisition
        if !(1...10).contains(d.execution.attemptLimitPerTrial) { issue("execution", "attempts per trial must be bounded (1–10)") }
        if d.execution.trials.isEmpty || Set(d.execution.trials.map(\.id)).count != d.execution.trials.count { issue("execution", "trials must be listed once each") }
        if d.execution.nominalDurationMs <= 0 { issue("execution", "the duration must be positive") }
        if d.execution.interruptionPolicy != "invalidateCurrentAttempt" { issue("execution", "an interruption must invalidate the current attempt") }
        if !timeDomains.contains(d.acquisition.timeDomain) { issue("timing", "unknown time domain \(d.acquisition.timeDomain)") }
        if d.acquisition.window.lengthMs != d.execution.nominalDurationMs { issue("timing", "the window and the nominal duration differ") }
        if !inclusions.contains(d.acquisition.window.inclusion) { issue("timing", "unknown window inclusion \(d.acquisition.window.inclusion)") }
        if !["proxy", "measured"].contains(d.acquisition.cue.kind) { issue("timing", "a cue is a measured onset or a labelled proxy") }
        if d.acquisition.geometry != "freezePerAttempt" { issue("acquisition", "geometry must be frozen per attempt") }
        for r in d.measurements + d.qualityGates where r.name.isEmpty || !isSemver(r.version) { issue("references", "\(r) is not name@MAJOR.MINOR.PATCH") }
        if d.presentation.instructionKeys.isEmpty { issue("presentation", "no instructions") }

        out += validate(d.workflow)
        return out
    }

    public static func validate(_ wf: Workflow) -> [Issue] {
        var out: [Issue] = []
        func issue(_ code: String, _ message: String) { out.append(Issue(code: code, message: message)) }
        let ids = wf.states.map(\.id)
        if Set(ids).count != ids.count { issue("graph", "a state is declared twice") }
        let byID = Dictionary(wf.states.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard byID[wf.initial] != nil else { issue("graph", "initial state \(wf.initial) is not declared"); return out }
        let stopping = wf.states.filter { $0.stopping == true }
        if stopping.count != 1 { issue("graph", "exactly one stopping state is required") }
        if wf.states.filter({ $0.attemptEntry == true }).count != 1 { issue("graph", "exactly one attempt entry is required") }
        for t in ["completed", "interrupted", "canceled"] where !wf.states.contains(where: { $0.terminal == t }) {
            issue("graph", "no \(t) state")
        }
        for s in wf.states {
            if let t = s.terminal, !terminals.contains(t) { issue("graph", "\(s.id): unknown terminal \(t)") }
            if s.acceptsSamples == true && s.physical != true { issue("graph", "\(s.id) takes samples but is not marked physical") }
            if s.terminal != nil && (s.acceptsSamples == true || s.physical == true || s.stopping == true) { issue("graph", "\(s.id): a terminal state does nothing") }
        }
        // Transitions
        var seen: [String: [Int]] = [:]
        for t in wf.transitions {
            let key = "\(t.from) --\(t.on)-->"
            guard let from = byID[t.from], let to = byID[t.to] else { issue("graph", "\(key) \(t.to): undeclared state"); continue }
            if !ProtocolEventPayload.types.contains(t.on) { issue("events", "\(key): unknown event") }
            if ProtocolEventPayload.builtIn.contains(t.on) { issue("events", "\(key): handled by the runtime, not by definitions") }
            // `completed` ends an attempt, not the instance: the instance commits from there. Nothing leaves the others.
            if (from.terminal != nil && from.terminal != "completed") || from.stopping == true {
                issue("graph", "\(key): no transitions out of interrupted, canceled, committed or stopping states")
            }
            if to.stopping == true { issue("graph", "\(key): only the platform's stop path enters the stopping state") }
            if to.terminal == "interrupted" || to.terminal == "canceled" {
                if t.on != "eligibilityEvaluated" { issue("graph", "\(key): attempts end as interrupted or canceled only through the stop path") }
            }
            if let g = t.guardExpr {
                let names = g.names
                for p in names.predicates where !predicates.contains(p) { issue("guards", "\(key): predicate \(p) is not approved") }
                for f in names.facts where !facts.contains(f) { issue("guards", "\(key): fact \(f) is not known") }
            }
            if to.acceptsSamples == true && !(t.effects ?? []).contains(.scheduleDeadline) {
                issue("timing", "\(key): acquiring without scheduling the end of the window")
            }
            if (t.effects ?? []).contains(.publishResult) && !(t.guardExpr?.names.predicates.contains("result.eligible") ?? false) {
                issue("result", "\(key): a result is published only behind result.eligible")
            }
            seen[key, default: []].append(t.priority ?? 0)
        }
        for (key, priorities) in seen where priorities.count > 1 && Set(priorities).count != priorities.count {
            issue("determinism", "\(key): several transitions without distinct priorities")
        }
        // Reachability: the definition's transitions plus the runtime's own edges.
        var edges: [String: Set<String>] = [:]
        for t in wf.transitions { edges[t.from, default: []].insert(t.to) }
        let entry = wf.states.first { $0.attemptEntry == true }?.id
        for s in wf.states {
            if s.terminal == nil && s.stopping != true, let stop = stopping.first?.id { edges[s.id, default: []].insert(stop) }
            if ["completed", "interrupted", "canceled"].contains(s.terminal ?? ""), let entry { edges[s.id, default: []].insert(entry) }
        }
        if let stop = stopping.first {
            for s in wf.states where s.terminal == "interrupted" || s.terminal == "canceled" { edges[stop.id, default: []].insert(s.id) }
        }
        var reached: Set<String> = [wf.initial]
        var queue = [wf.initial]
        while let s = queue.popLast() {
            for n in edges[s] ?? [] where reached.insert(n).inserted { queue.append(n) }
        }
        for s in ids where !reached.contains(s) { issue("graph", "\(s) cannot be reached") }
        // No loops in the definition's own transitions: retries go through attemptBegan, which is bounded.
        var marks: [String: Int] = [:]
        func cyclic(_ s: String) -> Bool {
            if marks[s] == 1 { return true }
            if marks[s] == 2 { return false }
            marks[s] = 1
            for t in wf.transitions where t.from == s && t.to != s { if cyclic(t.to) { return true } }
            if wf.transitions.contains(where: { $0.from == s && $0.to == s }) { return true }
            marks[s] = 2
            return false
        }
        if ids.contains(where: cyclic) { issue("graph", "a loop that does not go through a new attempt") }
        return out
    }

    static func isSemver(_ v: String) -> Bool {
        let parts = v.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 3 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) && ($0 == "0" || $0.first != "0") }
    }
}
