#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Check the exercise library before it ships (run by Checks/static-check.py; standard library only).

motions.json is the one editable copy of the motion data. This checks that every exercise can be drawn by the
viewer page and listed by the app: unique ids, names, descriptions and cues in English, Chinese and Spanish, a
known body area and position, a positive duration, keyframes from phase 0 to 1 in order, every keyframe with the
same pose fields as the first (the page blends them field by field), finite numbers, the review status that says
it is not validated, and the Desk Break provenance (MIT, the imported revision). It also checks that the page has
no copy of the data of its own and allows no network loads.
"""
import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
LIB = ROOT / 'MoveWell/Features/Exercise/Library'
AREAS = {'neck', 'upper-body', 'trunk'}
POSITIONS = {'seated', 'standing'}


def shape(v):
    """The pose's structure without its numbers: two keyframes must match for the page to blend them."""
    if isinstance(v, dict):
        return {k: shape(x) for k, x in v.items()}
    if isinstance(v, list):
        return [shape(x) for x in v]
    if isinstance(v, (int, float)) and not isinstance(v, bool):
        return 'number'          # 0 and 0.055 are both numbers to the page
    return type(v).__name__


def numbers(v):
    if isinstance(v, dict):
        for x in v.values():
            yield from numbers(x)
    elif isinstance(v, list):
        for x in v:
            yield from numbers(x)
    elif isinstance(v, (int, float)) and not isinstance(v, bool):
        yield v


def check() -> list[str]:
    bad: list[str] = []
    data = json.loads((LIB / 'motions.json').read_text(encoding='utf-8'))
    revision = (ROOT / 'Research/exercise-library/SOURCE_COMMIT.txt').read_text().strip()
    ex = data.get('exercises') or []
    if len(ex) < 1:
        bad.append('no exercises')
    ids = [e.get('id') for e in ex]
    if len(set(ids)) != len(ids):
        bad.append('duplicate ids')
    for e in ex:
        i = e.get('id', '?')
        if not re.fullmatch(r'[a-z0-9_]+', str(i)):
            bad.append(f'{i}: id must be lower case letters, digits and _')
        for field in ('name', 'description', 'cue'):
            for lang in ('en', 'zh', 'es'):
                if not str((e.get(field) or {}).get(lang) or '').strip():
                    bad.append(f'{i}: {field}.{lang} missing')
        if e.get('category') not in AREAS:
            bad.append(f'{i}: category {e.get("category")!r}')
        if e.get('mode') not in POSITIONS:
            bad.append(f'{i}: mode {e.get("mode")!r}')
        if e.get('mode') == 'seated' and 'chair' not in e.get('equipment', []):
            bad.append(f'{i}: seated without a chair')
        if not (isinstance(e.get('duration_s'), (int, float)) and e['duration_s'] > 0):
            bad.append(f'{i}: duration_s')
        if e.get('interpolation') not in ('smooth', 'linear'):
            bad.append(f'{i}: interpolation')
        if 'not_clinically_validated' not in str(e.get('review_status')):
            bad.append(f'{i}: review_status must say it is not clinically validated')
        prov = e.get('provenance') or {}
        if prov.get('license') != 'MIT' or prov.get('revision') != revision or 'desk-break' not in str(prov.get('source')):
            bad.append(f'{i}: provenance (Desk Break, MIT, revision {revision[:7]})')
        kf = e.get('keyframes') or []
        if len(kf) < 2:
            bad.append(f'{i}: fewer than two keyframes')
            continue
        phases = [k.get('phase') for k in kf]
        if phases[0] != 0 or phases[-1] != 1 or any(b <= a for a, b in zip(phases, phases[1:])):
            bad.append(f'{i}: phases must run from 0 to 1 in order')
        first = shape(kf[0].get('pose'))
        for n, k in enumerate(kf):
            if shape(k.get('pose')) != first:
                bad.append(f'{i}: keyframe {n} has other pose fields than keyframe 0')
            if not all(math.isfinite(x) for x in numbers(k.get('pose'))):
                bad.append(f'{i}: keyframe {n} has a number that is not finite')
    page = (LIB / 'exercise-library.html').read_text(encoding='utf-8')
    if '"keyframes"' in page or re.search(r'const EXERCISE_LIBRARY = \{', page):
        bad.append('the page has its own copy of the motion data: motions.json must be the only one')
    if 'window.__MW_LIBRARY__' not in page:
        bad.append('the page does not read window.__MW_LIBRARY__')
    if '<meta http-equiv="Content-Security-Policy" content="default-src \'none\';' not in page:
        bad.append('the page must allow no loads (Content-Security-Policy)')
    if re.search(r'(src|href)\s*=\s*["\']?(https?:)?//', page) or re.search(r'\bfetch\(|XMLHttpRequest|WebSocket|importScripts', page):
        bad.append('the page must not load anything')
    if 'Copyright (c) 2026 Shlomy Reshef' not in page:
        bad.append('the page lost the Desk Break MIT notice')
    return bad


if __name__ == '__main__':
    problems = check()
    for p in problems:
        print('exercise library:', p)
    if problems:
        sys.exit(1)
    n = len(json.loads((LIB / 'motions.json').read_text(encoding='utf-8'))['exercises'])
    print(f'PASS: {n} exercises, three languages, drawable keyframes, Desk Break provenance; the page has no data of its own and loads nothing.')
