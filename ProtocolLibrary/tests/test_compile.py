#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""The protocol compiler's gates, each made to fail on a copy of the library (nothing in the repository changes):
floats, duplicate keys, YAML 1.1 booleans, dangling references, a workflow that does not resolve, an untranslated
instruction, a schema violation, a protocol defined twice, and drift of the compiled outputs.

    python3 ProtocolLibrary/tests/test_compile.py
"""
import shutil, subprocess, sys, tempfile
from pathlib import Path

lib = Path(__file__).resolve().parents[1]
root = lib.parent
passed = 0


def make_copy() -> Path:
    tmp = Path(tempfile.mkdtemp(prefix='protolib-'))
    shutil.copytree(lib, tmp / 'ProtocolLibrary', ignore=shutil.ignore_patterns('tests', '__pycache__'))
    (tmp / 'MoveWell' / 'Protocol' / 'Resources').mkdir(parents=True)
    shutil.copy(root / 'MoveWell' / 'Localizable.xcstrings', tmp / 'MoveWell' / 'Localizable.xcstrings')
    for f in (root / 'MoveWell' / 'Protocol' / 'Resources').glob('*.json'):
        shutil.copy(f, tmp / 'MoveWell' / 'Protocol' / 'Resources' / f.name)
    return tmp


def run(tmp: Path, *args) -> subprocess.CompletedProcess:
    return subprocess.run([sys.executable, '-I', '-W', 'ignore', str(tmp / 'ProtocolLibrary' / 'compile.py'), *args],
                          capture_output=True, text=True)


def expect_failure(name: str, edit, needle: str, args=('--check',)):
    global passed
    tmp = make_copy()
    try:
        edit(tmp / 'ProtocolLibrary')
        r = run(tmp, *args)
        assert r.returncode != 0, f'{name}: the compiler accepted it\n{r.stdout}'
        assert needle in r.stderr, f'{name}: expected {needle!r} in\n{r.stderr}'
        passed += 1
        print(f'✓ {name}')
    finally:
        shutil.rmtree(tmp)


def replace(path: Path, old: str, new: str):
    s = path.read_text()
    assert old in s, (path, old)
    path.write_text(s.replace(old, new, 1))


definition = lambda p: p / 'definitions' / 'screenTap.yaml'
workflow = lambda p: p / 'workflows' / 'screenTap.workflow.yaml'

# The library as it is compiles and matches its outputs.
tmp = make_copy()
r = run(tmp, '--check')
shutil.rmtree(tmp)
assert r.returncode == 0, r.stderr
passed += 1
print('✓ the library as it is: compiled outputs match their sources')

expect_failure('a fractional number', lambda p: replace(definition(p), 'attemptLimitPerTrial: 3', 'attemptLimitPerTrial: 2.5'), 'fractional number')
expect_failure('a duplicate key', lambda p: replace(definition(p), "status: experimental\n", "status: experimental\nstatus: confirmed\n"), 'duplicate key')
expect_failure('a dangling measurement', lambda p: replace(definition(p), 'touch.tapMetrics@1.0.0', 'touch.tapMetrics@9.9.9'), 'does not resolve')
expect_failure('a quality gate that is not one', lambda p: replace(definition(p), 'touch.geometryConsistency@1.0.0', 'touch.tapMetrics@1.0.0'), 'not a qualityGate')
expect_failure('a workflow that does not resolve', lambda p: replace(definition(p), 'screenTap.workflow@0.1.0', 'screenTap.workflow@0.2.0'), 'workflowRef')
expect_failure('an untranslated instruction', lambda p: replace(definition(p), '"Tap the two circles in turn', '"Tap the circles in turn'), 'not translated')
expect_failure('a schema violation (unbounded retries)', lambda p: replace(definition(p), 'attemptLimitPerTrial: 3', 'attemptLimitPerTrial: 0'), 'schema: execution/attemptLimitPerTrial')
expect_failure('a schema violation (unknown effect)', lambda p: replace(workflow(p), 'effects: [requestDevices]', 'effects: [launchRocket]'), 'schema: workflow/transitions')
expect_failure('YAML 1.1 booleans are not booleans here', lambda p: replace(definition(p), 'preserveRawEvents: true', 'preserveRawEvents: yes'), 'schema: acquisition/preserveRawEvents')
expect_failure('the same id@version twice with different content',
               lambda p: (shutil.copy(definition(p), p / 'definitions' / 'screenTapCopy.yaml'),
                          replace(p / 'definitions' / 'screenTapCopy.yaml', 'nominalDurationMs: 30000', 'nominalDurationMs: 30001')),
               'defined twice')
expect_failure('drift: a compiled file edited by hand',
               lambda p: replace(p.parent / 'MoveWell' / 'Protocol' / 'Resources' / 'screenTap.protocol.json', '"attemptLimitPerTrial": 3', '"attemptLimitPerTrial": 4'),
               'differs: MoveWell/Protocol/Resources/screenTap.protocol.json')
expect_failure('drift: a source changed without compiling', lambda p: replace(definition(p), 'title: Two-target tapping', 'title: Two-target finger tapping'), 'differs:')
print(f'compile: {passed} checks passed')
