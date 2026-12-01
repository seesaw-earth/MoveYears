#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""The protocol compiler (build time; PROTOCOL_SCHEMA.md).

Reads the authoring YAML in ProtocolLibrary/ and writes the immutable compiled JSON the app loads:

  definitions/*.yaml   one protocol each (id, version, …, workflowRef)
  workflows/*.yaml     the steps a definition refers to (id@version)
  registry/*.yaml      measurements, quality gates and platform policies (id@version)
  schema/protocol-definition.schema.json   the JSON Schema of a compiled definition (draft 2020-12)

Gates (any failure stops the build):
  - YAML: no floats anywhere (quantities are integers in named units), no duplicate keys, no tags
  - every reference resolves to exactly one registry entry or workflow; no id@version defined twice with different content
  - the instruction keys are in MoveWell/Localizable.xcstrings, translated into zh-Hans and es
  - the compiled definition validates against the schema (jsonschema, Draft 2020-12)
  - ProtocolKit's own validator (graph, guards, safety rules) runs on the result in `swift test` and Checks/linux
    (protocol_main.swift): the same code the app runs when it loads a protocol

Outputs:
  MoveWell/Protocol/Resources/<name>.protocol.json   {format, contentHash, definition}; contentHash is SHA-256 over the
                                                     canonical bytes of `definition` (RFC 8785 for integer-only JSON:
                                                     sorted keys, no whitespace), never over a field holding it
  MoveWell/Protocol/Resources/protocols.lock.json    every protocol, its hash, and each dependency's hash
  ProtocolLibrary/build/data-dictionary.json         event types and their fields; measurement outputs and units
  ProtocolLibrary/build/<name>.graph.md              the state graph (Mermaid) and every transition
  ProtocolLibrary/build/<name>.summary.md            a human-readable summary for review

  python3 ProtocolLibrary/compile.py           write the outputs
  python3 ProtocolLibrary/compile.py --check   fail if the outputs on disk differ from the sources (drift)

Needs PyYAML and jsonschema (pip install pyyaml 'jsonschema>=4.18'). Integrity, not authenticity: a hash says the
bytes are unchanged, not who wrote them; signed external protocol packs are out of scope.
"""
from __future__ import annotations
import hashlib, json, re, sys
from pathlib import Path

GENERATOR = 'ProtocolLibrary/compile.py 1'
FORMAT = 'movewell.protocol/1'
LOCK_FORMAT = 'movewell.protocol-lock/1'
SCHEMA_DIALECT = 'https://json-schema.org/draft/2020-12/schema'

lib = Path(__file__).resolve().parent
root = lib.parent
resources = root / 'MoveWell' / 'Protocol' / 'Resources'
build = lib / 'build'

try:
    import yaml
except ImportError:
    sys.exit('compile.py needs PyYAML: pip install pyyaml')
try:
    import jsonschema
    from jsonschema import Draft202012Validator
except ImportError:
    sys.exit("compile.py needs jsonschema 4.18 or later: pip install 'jsonschema>=4.18'")

errors: list[str] = []


class StrictLoader(yaml.SafeLoader):
    """Safe YAML that refuses duplicate keys and floats."""


def _mapping(loader, node, deep=False):
    keys = set()
    for k, _ in node.value:
        key = loader.construct_object(k, deep=deep)
        if key in keys:
            raise yaml.constructor.ConstructorError(None, None, f'duplicate key {key!r}', k.start_mark)
        keys.add(key)
    return loader.construct_mapping(node, deep=deep)


def _float(loader, node):
    raise yaml.constructor.ConstructorError(None, None, f'a fractional number ({node.value}); use integer units', node.start_mark)


StrictLoader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, _mapping)
StrictLoader.add_constructor('tag:yaml.org,2002:float', _float)
# YAML 1.2 booleans: only true and false (YAML 1.1 would read the key `on`, and yes/no/off, as booleans).
StrictLoader.yaml_implicit_resolvers = {k: [r for r in v if r[0] != 'tag:yaml.org,2002:bool']
                                        for k, v in yaml.SafeLoader.yaml_implicit_resolvers.items()}
StrictLoader.add_implicit_resolver('tag:yaml.org,2002:bool', re.compile(r'^(?:true|false)$'), list('tf'))


def load_yaml(path: Path):
    try:
        return yaml.load(path.read_text(), Loader=StrictLoader)
    except yaml.YAMLError as e:
        errors.append(f'{path.relative_to(root)}: {e}')
        return None


def canonical(value) -> bytes:
    """RFC 8785 for integer-only JSON with ASCII keys: Python's sort order is UTF-16 order there."""
    def check(v, where):
        if isinstance(v, bool) or v is None or isinstance(v, str):
            return
        if isinstance(v, int):
            if abs(v) > 2**53 - 1:
                errors.append(f'{where}: integer out of range')
            return
        if isinstance(v, float):
            errors.append(f'{where}: a fractional number; use integer units')
            return
        if isinstance(v, list):
            for i, x in enumerate(v):
                check(x, f'{where}[{i}]')
            return
        if isinstance(v, dict):
            for k, x in v.items():
                if not isinstance(k, str) or not k.isascii():
                    errors.append(f'{where}: key {k!r} is not an ASCII string')
                check(x, f'{where}.{k}')
            return
        errors.append(f'{where}: {type(v).__name__} is not JSON')
    check(value, '$')
    return json.dumps(value, sort_keys=True, separators=(',', ':'), ensure_ascii=False).encode('utf-8')


def sha256(data: bytes) -> str:
    return 'sha256:' + hashlib.sha256(data).hexdigest()


def pretty(value) -> str:
    return json.dumps(value, sort_keys=True, indent=2, ensure_ascii=False) + '\n'


# MARK: registry and workflows

registry: dict[str, dict] = {}          # "id@version" → entry


def add_entry(ref: str, entry: dict, where: str):
    if ref in registry and canonical(registry[ref]) != canonical(entry):
        errors.append(f'{where}: {ref} is defined twice with different content')
    registry[ref] = entry


for f in sorted((lib / 'registry').glob('*.yaml')):
    for e in load_yaml(f) or []:
        if not isinstance(e, dict) or 'id' not in e or 'version' not in e:
            errors.append(f'{f.relative_to(root)}: an entry needs id and version')
            continue
        add_entry(f"{e['id']}@{e['version']}", e, str(f.relative_to(root)))

workflows: dict[str, dict] = {}
for f in sorted((lib / 'workflows').glob('*.yaml')):
    w = load_yaml(f)
    if not isinstance(w, dict) or 'id' not in w or 'version' not in w:
        errors.append(f'{f.relative_to(root)}: a workflow needs id and version')
        continue
    ref = f"{w['id']}@{w['version']}"
    if ref in workflows and canonical(workflows[ref]) != canonical(w):
        errors.append(f'{f.relative_to(root)}: {ref} is defined twice with different content')
    workflows[ref] = w

catalog = json.loads((root / 'MoveWell' / 'Localizable.xcstrings').read_text())['strings']


def translated(key: str) -> list[str]:
    entry = catalog.get(key)
    if not entry:
        return ['en', 'zh-Hans', 'es']
    missing = []
    for lang in ['zh-Hans', 'es']:
        unit = entry.get('localizations', {}).get(lang, {}).get('stringUnit', {})
        if unit.get('state') != 'translated' or not unit.get('value'):
            missing.append(lang)
    return missing


# MARK: definitions

schema_path = lib / 'schema' / 'protocol-definition.schema.json'
schema = json.loads(schema_path.read_text())
if schema.get('$schema') != SCHEMA_DIALECT:
    errors.append(f'the schema must be {SCHEMA_DIALECT}')
Draft202012Validator.check_schema(schema)
validator = Draft202012Validator(schema)

outputs: dict[Path, str] = {}
compiled_index: list[dict] = []
seen_protocols: dict[str, bytes] = {}

for f in sorted((lib / 'definitions').glob('*.yaml')):
    where = str(f.relative_to(root))
    d = load_yaml(f)
    if not isinstance(d, dict):
        errors.append(f'{where}: not a definition')
        continue
    d = json.loads(json.dumps(d))       # plain JSON types
    deps: dict[str, str] = {}

    def resolve(ref: str, kind: str | None = None) -> dict | None:
        e = registry.get(ref)
        if e is None:
            errors.append(f'{where}: {ref} does not resolve to a registry entry')
            return None
        if kind and e.get('kind', 'measurement') != kind:
            errors.append(f'{where}: {ref} is a {e.get("kind", "measurement")}, not a {kind}')
        deps[ref] = sha256(canonical(e))
        return e

    wref = d.pop('workflowRef', None)
    w = workflows.get(wref) if wref else None
    if w is None:
        errors.append(f'{where}: workflowRef {wref!r} does not resolve')
    else:
        d['workflow'] = w
        deps[wref] = sha256(canonical(w))
    for ref in d.get('measurements', []):
        resolve(ref)
    for ref in d.get('qualityGates', []):
        resolve(ref, 'qualityGate')
    policy = d.get('safety', {}).get('platformPolicy')
    if policy:
        resolve(policy, 'platformPolicy')
    # Registry references are {"ref": …} objects in the compiled form.
    d['measurements'] = [{'ref': r} for r in d.get('measurements', [])]
    d['qualityGates'] = [{'ref': r} for r in d.get('qualityGates', [])]
    if policy:
        d['safety']['platformPolicy'] = {'ref': policy}
    d['dependencies'] = [{'ref': r, 'contentHash': h} for r, h in sorted(deps.items())]
    for key in d.get('presentation', {}).get('instructionKeys', []):
        missing = translated(key)
        if missing:
            errors.append(f'{where}: instruction {key!r} is not translated into {", ".join(missing)} (Localizable.xcstrings)')
    for err in sorted(validator.iter_errors(d), key=lambda e: list(e.absolute_path)):
        path = '/'.join(str(p) for p in err.absolute_path) or '(root)'
        errors.append(f'{where}: schema: {path}: {err.message}')

    body = canonical(d)
    content_hash = sha256(body)
    pid = f"{d.get('id')}@{d.get('version')}"
    if pid in seen_protocols and seen_protocols[pid] != body:
        errors.append(f'{where}: {pid} is defined twice with different content')
    seen_protocols[pid] = body
    name = str(d.get('id', 'unnamed')).split('.')[-1]
    out = resources / f'{name}.protocol.json'
    outputs[out] = pretty({'format': FORMAT, 'contentHash': content_hash, 'definition': d})
    compiled_index.append({'id': d.get('id'), 'version': d.get('version'), 'file': out.name, 'contentHash': content_hash,
                           'status': d.get('status'), 'dependencies': d['dependencies']})

    # Graph report and summary, for review.
    wf = d.get('workflow', {})
    lines = [f'# {d.get("title")} — state graph', '', f'`{pid}` · `{content_hash}` · generated by {GENERATOR}; do not edit.', '',
             'The runtime adds the platform\'s own edges (dashed): stop from every state that is not terminal, the end of a',
             'stop, and new attempts (bounded) from an attempt\'s end.', '', '```mermaid', 'stateDiagram-v2', f'    [*] --> {wf.get("initial")}']
    states = wf.get('states', [])
    stopping = next((s['id'] for s in states if s.get('stopping')), None)
    entry = next((s['id'] for s in states if s.get('attemptEntry')), None)
    for t in wf.get('transitions', []):
        lines.append(f'    {t["from"]} --> {t["to"]}: {t["on"]}')
    for s in states:
        if s.get('terminal') in ('completed', 'interrupted', 'canceled') and entry:
            lines.append(f'    {s["id"]} --> {entry}: attemptBegan')
        if s.get('terminal') in ('interrupted', 'canceled') and stopping:
            lines.append(f'    {stopping} --> {s["id"]}: cleanupConfirmed')
        if s.get('terminal'):
            lines.append(f'    {s["id"]} --> [*]')
    lines += ['```', '', f'Every state that is not terminal also goes to `{stopping}` on stopRequested or safetyInterruption.', '',
              '| From | Event | Guard | To | Effects | Priority |', '|---|---|---|---|---|---|']
    for t in wf.get('transitions', []):
        lines.append(f'| {t["from"]} | {t["on"]} | `{json.dumps(t.get("guard"), sort_keys=True) if t.get("guard") else "—"}` | {t["to"]} | '
                     f'{", ".join(t.get("effects", [])) or "—"} | {t.get("priority", "—")} |')
    outputs[build / f'{name}.graph.md'] = '\n'.join(lines) + '\n'

    ex, acq, pub = d.get('execution', {}), d.get('acquisition', {}), d.get('publication', {})
    summary = [f'# {d.get("title")}', '', f'`{pid}` · status **{d.get("status")}** · `{content_hash}`', '',
               f'Generated by {GENERATOR} from `{where}`; do not edit.', '',
               '## What it is', '', d.get('source', {}).get('digitalAdaptation', ''), '',
               f'- Relationship to its source: {d.get("source", {}).get("relationship")} — {d.get("source", {}).get("reference")}',
               f'- Implementation: `{d.get("source", {}).get("implementation")}`; measurement: `{d.get("source", {}).get("measurement")}`',
               f'- Intended use: {", ".join(d.get("intendedUse", []))}. Population: {d.get("population")}',
               '', '## How it runs', '',
               f'- Trials: {", ".join(t["id"] for t in ex.get("trials", []))}; {ex.get("nominalDurationMs")} ms each; '
               f'at most {ex.get("attemptLimitPerTrial")} attempts per trial; an interruption invalidates the attempt.',
               f'- Clock: `{acq.get("timeDomain")}`. Cue: `{acq.get("cue", {}).get("source")}` ({acq.get("cue", {}).get("kind")}). '
               f'Window: {acq.get("window", {}).get("lengthMs")} ms from the cue, `{acq.get("window", {}).get("inclusion")}`.',
               f'- Required before the first attempt: {", ".join(d.get("safety", {}).get("requiredConditions", []))} '
               f'(unknown counts as {d.get("safety", {}).get("unknownHandling")}).',
               '', '## What it measures and may claim', '']
    for m in d.get('measurements', []):
        e = registry.get(m['ref'], {})
        summary.append(f'- `{m["ref"]}` — {e.get("implementation")}: ' + ', '.join(f'{o["name"]} ({o["unit"]})' for o in e.get('outputs', [])))
    summary += [f'- Quality gates: {", ".join(g["ref"] for g in d.get("qualityGates", []))}',
                f'- Scoring: {d.get("resultPolicy", {}).get("clinicalScoring")}. Claim: {pub.get("claim")}. '
                f'Public build: {pub.get("publicBuild")}; research build: {pub.get("researchBuild")}.',
                f'- Compatibility: acquisition {d.get("compatibility", {}).get("acquisition")}, measurement '
                f'{d.get("compatibility", {}).get("measurement")}, longitudinal {d.get("compatibility", {}).get("longitudinal")}. '
                f'{d.get("compatibility", {}).get("notes")}',
                '', '## Pinned dependencies', ''] + [f'- `{x["ref"]}` `{x["contentHash"]}`' for x in d['dependencies']]
    outputs[build / f'{name}.summary.md'] = '\n'.join(summary) + '\n'

# The lockfile and the data dictionary.
outputs[resources / 'protocols.lock.json'] = pretty({
    'format': LOCK_FORMAT, 'generator': GENERATOR,
    'schema': {'dialect': SCHEMA_DIALECT, 'file': 'ProtocolLibrary/schema/protocol-definition.schema.json',
               'contentHash': sha256(canonical(schema)), 'validator': 'jsonschema>=4.18 (Draft202012Validator)'},
    'protocols': sorted(compiled_index, key=lambda p: (p['id'], p['version'])),
})
EVENTS = {   # ProtocolEventPayload (MoveWell/Protocol/ProtocolRuntime.swift); protocol_main.swift checks they agree.
    'eligibilityEvaluated': {'conditions': 'condition id → satisfied | notSatisfied | unknown'},
    'instructionsAcknowledged': {'revision': 'the instruction revision read'},
    'setupConfirmed': {'capabilities': 'capabilities available'},
    'attemptBegan': {'trial': "the definition's trial id; the attempt's IDs are in the envelope"},
    'startRequested': {}, 'acquisitionReady': {}, 'cueDelivered': {'source': 'what the cue time is (speechStarted …)'},
    'touchDown': {'x': 'screen points', 'y': 'screen points'}, 'touchUp': {},
    'deadlineReached': {}, 'trialRecorded': {}, 'artifactsCommitted': {'manifest': 'sha256 of the raw evidence manifest'},
    'resultConfirmed': {}, 'resultCommitted': {'receipt': 'the instance ID the result was saved under'},
    'stopRequested': {'reason': 'words'}, 'safetyInterruption': {'reason': 'words'}, 'cleanupConfirmed': {},
}
outputs[build / 'data-dictionary.json'] = pretty({
    'generator': GENERATOR,
    'envelope': {'id': 'UUID', 'identity': 'sessionID, instanceID, trialID, attemptID (UUIDs)', 'producerID': 'string',
                 'producerSequence': 'integer from 1, per producer', 'causationEffectID': 'the effect answered, if any',
                 'time': {'domain': 'the clock (touchHostUptime …)', 'seconds': 'on that clock'}},
    'events': EVENTS,
    'measurements': {ref: {'implementation': e.get('implementation'), 'outputs': e.get('outputs'), 'coordinateSystem': e.get('coordinateSystem')}
                     for ref, e in sorted(registry.items()) if e.get('kind', 'measurement') == 'measurement'},
})

if errors:
    print('compile.py: FAIL', file=sys.stderr)
    for e in errors:
        print('  ' + e, file=sys.stderr)
    sys.exit(1)

if '--check' in sys.argv:
    drift = [str(p.relative_to(root)) for p, text in outputs.items() if not p.exists() or p.read_text() != text]
    stale = [str(p.relative_to(root)) for p in list(resources.glob('*.json')) + list(build.glob('*'))
             if p not in outputs]
    if drift or stale:
        print('compile.py --check: the compiled protocols differ from their sources; run python3 ProtocolLibrary/compile.py',
              file=sys.stderr)
        for p in drift:
            print(f'  differs: {p}', file=sys.stderr)
        for p in stale:
            print(f'  not generated: {p}', file=sys.stderr)
        sys.exit(1)
    print(f'compile.py --check: {len(compiled_index)} protocol(s) match their sources (jsonschema {jsonschema.__version__ if hasattr(jsonschema, "__version__") else "?"})')
else:
    resources.mkdir(parents=True, exist_ok=True)
    build.mkdir(parents=True, exist_ok=True)
    for p, text in outputs.items():
        p.write_text(text)
    print(f'compile.py: {len(compiled_index)} protocol(s) compiled: ' + ', '.join(f'{p["id"]}@{p["version"]} {p["contentHash"][:19]}…' for p in compiled_index))
