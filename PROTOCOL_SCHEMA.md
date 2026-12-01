# Protocol definitions — schema 1.0.0

How a movement protocol is written, compiled and checked in MoveWell. Plan: *MoveYears — Protocol Engine and
Scientific Engineering Improvement Plan* (2026-11-26), §5. The runtime that executes a compiled definition is in
`PROTOCOL_RUNTIME.md`.

> **Status.** One protocol exists: `moveyears.assessment.screenTap@0.1.0`, a description of the two-target tapping task
> the app already runs. It is **experimental**: no cut-off, no score, recorded for the doctor. It runs only in shadow
> beside the existing screen (Gate C), behind a developer flag. Nothing here is an approved clinical protocol.

## 1. Where things are

| Path | What |
|---|---|
| `ProtocolLibrary/definitions/*.yaml` | One protocol each (authoring form; build time only, never in the app bundle) |
| `ProtocolLibrary/workflows/*.yaml` | The step graphs definitions refer to (`workflowRef: name@version`) |
| `ProtocolLibrary/registry/measurements.yaml`, `rules.yaml` | Measurement IDs, quality gates, platform policies (`id@version`) |
| `ProtocolLibrary/schema/protocol-definition.schema.json` | JSON Schema of a compiled definition (draft 2020-12) |
| `ProtocolLibrary/compile.py` | The compiler; `--check` fails on drift |
| `ProtocolLibrary/tests/test_compile.py` | Each compiler gate made to fail on a copy |
| `MoveWell/Protocol/Resources/<name>.protocol.json` | Compiled, immutable; bundled with the app |
| `MoveWell/Protocol/Resources/protocols.lock.json` | Every protocol, its content hash, each dependency's hash |
| `ProtocolLibrary/build/` | Generated for review: `<name>.summary.md`, `<name>.graph.md` (Mermaid), `data-dictionary.json` |

## 2. Field groups

| Group | Fields | Rules |
|---|---|---|
| Identity | `schemaVersion` (1.0.0), `id` (namespaced, ≥ 3 dot-separated names), `version` (MAJOR.MINOR.PATCH), `title` | A version never changes content: the same `id@version` with other content fails the compiler |
| Evidence | `status`: experimental · confirmed · validated | `publication.claim` may not exceed it; experimental keeps results experimental |
| Scientific intent | `source` (implementation, measurement, relationship, reference, revision, digitalAdaptation), `intendedUse`, `population` | The reference is described, not adopted; the digital adaptation says how it differs |
| Execution | `modes`, `requiredCapabilities`, `trials` (ids, hands), `nominalDurationMs`, `interruptionPolicy` (invalidateCurrentAttempt), `attemptLimitPerTrial` (1–10) | Bounded retries; integers in named units |
| Acquisition | `timeDomain` (touchHostUptime, hostUptime, videoPTS, audioHostTime), `cue` (source, `proxy` or `measured`), `window` (lengthMs, inclusion `touchDownClosed`), `preserveRawEvents`, `geometry` (freezePerAttempt) | The window equals the nominal duration; a cue that is a proxy says so |
| Safety | `requiredConditions`, `unknownHandling` (notSatisfied only), `platformPolicy` (movewell.platform.safety@1.0.0) | No definition can switch the platform policy off |
| Measurement | `measurements`, `qualityGates`: registry references | Each resolves to exactly one registry entry of the right kind |
| Result | `resultPolicy`: clinicalScoring (prohibited · allowed), missingTrace (incompleteEvidence), preserveExperimentalStatus | A prohibited score is never published in any build |
| Presentation | `instructionRevision`, `instructionKeys` | Every key is in `Localizable.xcstrings`, translated into zh-Hans and es |
| Compatibility | acquisition, measurement, scoring, longitudinal: equivalent · conditionallyComparable · bridgeValidationRequired · notComparable · unknown · notApplicable; `notes` | Fingerprints alone never make two runs comparable |
| Publication | `claim`, `publicBuild` and `researchBuild`: hidden · descriptiveOnly · scored | Enforced in `ProtocolPublication.decide`, not by views |
| Workflow | `id`, `version`, `initial`, `states`, `transitions` (embedded from `workflowRef`) | See §4 |
| Dependencies | `[{ref, contentHash}]`, filled in by the compiler | Also in the lockfile |

## 3. Restricted JSON and the content hash

- Objects, arrays, strings, booleans, null, and integers within ±(2⁵³ − 1). **No fractions or exponents**: quantities are
  integers in named units (`nominalDurationMs: 30000`), so every reader agrees on the bytes. ASCII keys, no duplicates.
- YAML is read with YAML 1.2 booleans only (`true`/`false`; YAML 1.1 would read the key `on`, or `yes`, as booleans),
  no floats, no duplicate keys, safe types only.
- Canonical form: RFC 8785 (JCS) for this subset — keys sorted (ASCII: by bytes = UTF-16 code units), no whitespace,
  minimal string escapes, plain decimal integers. Python writes it with
  `json.dumps(sort_keys=True, separators=(',', ':'), ensure_ascii=False)`; Swift with `CanonicalJSON.serialize`.
- The compiled file is `{format, contentHash, definition}`; `contentHash` is `sha256:` + SHA-256 of the canonical bytes
  of `definition` only — never of a field holding the hash itself. The app recomputes it when loading
  (`CompiledProtocol.load`); `Tests/ProtocolKitTests` checks Swift and Python agree on the committed file, and that a
  file edited by one byte is refused.
- Integrity, not authenticity: a hash says the bytes are unchanged, not who wrote them. Signed external protocol packs
  are out of scope.

## 4. Workflows

States carry flags: `attemptEntry` (exactly one; attempts start here), `physical` (devices, cue or window under way —
never resumed after a relaunch), `acceptsSamples` (inside the timing window; must be physical), `acceptsLifts`
(after the window, lifts of touches that came down in it), `stopping` (exactly one), `terminal` (completed,
interrupted, canceled, committed). Transitions name a `from` state, an event (`on`), an optional guard, a `to` state,
enumerated `effects` and, where several share a state and event, a `priority`.

Guards are a bounded grammar — `all`, `any`, `not`, approved named `predicate`s, and `compare` of a named integer
fact (`attempt.number`, `trials.completed`, `taps.count`) — never code. The approved predicates are listed in
`ProtocolValidator.predicates`; anything else is rejected at load.

Effects are enumerated (`EffectKind`): requestDevices, deliverCue, scheduleDeadline (the three physical ones),
stopAcquisition, releaseResources, commitArtifacts, publishResult.

## 5. Gates

**Compiler (`compile.py`, build time):** strict YAML; every reference resolves (dangling, wrong kind and duplicate
`id@version` fail); instruction keys translated; JSON Schema validation (Draft202012Validator, jsonschema ≥ 4.18, the
schema's own dialect checked); outputs written, or `--check` compares them with what is on disk and fails on any
difference. `test_compile.py` makes each of these fail on a copy of the library.

**Validator (`ProtocolValidator`, at load, in the app, `swift test` and `Checks/linux/protocol_main.swift`):** schema
version, namespaced ID, semver; claims within evidence, no published score where scoring is prohibited; unknown is
not satisfied; the platform policy is the runtime's; bounded attempts; known clock, window equal to the duration,
known inclusion rule, frozen geometry; the graph — declared states, one stopping state, one attempt entry, the three
attempt terminals, no transition out of interrupted / canceled / committed / stopping, nothing but the platform's own
stop path into stopping, attempts end as interrupted or canceled only through it (or a failed eligibility), known
events and none of the runtime's own (stop, cleanup, samples, attempts), approved predicates and facts, every
acquiring state entered with scheduleDeadline, publishResult only behind `result.eligible`, distinct priorities for
overlapping transitions, every state reachable, and no loop that does not go through a new (bounded) attempt.

## 6. Adding or changing a protocol

1. Write or edit the YAML; new measurements and rules go in the registry with a new `version` (never change one in place).
2. `python3 ProtocolLibrary/compile.py`, then `python3 ProtocolLibrary/tests/test_compile.py` and `swift test`.
3. Review `ProtocolLibrary/build/<name>.summary.md` and `.graph.md` with the diff; commit sources and outputs together.
   `Checks/static-check.py` runs `compile.py --check`, so outputs that drift from their sources fail.
4. A new `version` of a protocol is a new definition: executions stay pinned to the hash they started with.

The runtime decides nothing clinical: cut-offs and scoring stay in `standards.json` and AssessmentKit, referenced by
measurement ID. No clinical threshold is invented in a definition.
