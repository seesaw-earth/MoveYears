# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Loads MoveWell/Assessment/Resources/standards.json (the same file the app bundles)."""
from __future__ import annotations
import json
from pathlib import Path

PATH = Path(__file__).resolve().parents[3] / 'MoveWell' / 'Assessment' / 'Resources' / 'standards.json'


def load(path: Path = PATH) -> dict:
    return json.loads(Path(path).read_text())


STANDARDS = load()


def cutoff(cid: str) -> dict:
    for c in STANDARDS['cutoffs']:
        if c['id'] == cid:
            return c
    raise KeyError(cid)


def compare(value: float, op: str, threshold: float) -> bool:
    return {'<': value < threshold, '<=': value <= threshold, '>': value > threshold, '>=': value >= threshold}[op]


def hits(cid: str, value: float) -> bool:
    c = cutoff(cid)
    return compare(value, c['op'], c['value'])


def validate(std: dict = STANDARDS) -> list[str]:
    """Static checks: every cut-off cites known sources, tables are ordered, codes exist for the measures."""
    errors = []
    sources = std['sources']
    for c in std['cutoffs']:
        for s in c['sources']:
            if s not in sources:
                errors.append(f'{c["id"]}: unknown source {s}')
        if c['op'] not in ('<', '<=', '>', '>='):
            errors.append(f'{c["id"]}: bad op {c["op"]}')
    for table in ('gait4m_points', 'chair5_points'):
        rows = [r for r in std['sppb'][table] if r['op'] != 'any']
        if [r['value'] for r in rows] != sorted(r['value'] for r in rows):
            errors.append(f'sppb.{table} not ascending')
        if [r['points'] for r in std['sppb'][table]] != sorted((r['points'] for r in std['sppb'][table]), reverse=True):
            errors.append(f'sppb.{table} points not descending')
    for name, norm in std['norms'].items():
        if norm['source'] not in sources:
            errors.append(f'norms.{name}: unknown source')
        ages = [(r['age_min'], r['age_max']) for r in norm['rows']]
        for (a0, a1), (b0, _) in zip(ages, ages[1:]):
            if b0 != a1 + 1:
                errors.append(f'norms.{name}: age bands not contiguous at {a1}/{b0}')
    fn = std.get('fitness_norms', {})
    for region, set_name in fn.get('preferred', {}).items():
        if not any(set_name in m['sets'] for m in fn.get('measures', {}).values()):
            errors.append(f'fitness_norms.preferred.{region}: unknown set {set_name}')
    for measure, m in fn.get('measures', {}).items():
        for set_name, ns in m['sets'].items():
            where = f'fitness_norms.{measure}.{set_name}'
            if ns['source'] not in sources:
                errors.append(f'{where}: unknown source')
            ages = [(r['age_min'], r['age_max']) for r in ns['rows']]
            for (a0, a1), (b0, _) in zip(ages, ages[1:]):
                if b0 != a1 + 1:
                    errors.append(f'{where}: age bands not contiguous at {a1}/{b0}')
            for r in ns['rows']:
                for sex in ('male', 'female'):
                    pct = r[sex]
                    keys = [k for k in ('p10', 'p25', 'p50', 'p75', 'p90') if k in pct]
                    if 'p25' not in pct or 'p75' not in pct:
                        errors.append(f'{where} {r["age_min"]} {sex}: needs p25 and p75')
                    values = [pct[k] for k in keys]
                    if values != sorted(values):
                        errors.append(f'{where} {r["age_min"]} {sex}: percentiles not ascending')
    for key, ch in std['change'].items():
        if ch['source'] not in sources:
            errors.append(f'change.{key}: unknown source')
        if ch['kind'] == 'mcid_by_sex' and not ('mcid_male' in ch and 'mcid_female' in ch):
            errors.append(f'change.{key}: mcid_by_sex needs mcid_male and mcid_female')
    for s in std['sources'].values():
        if not s.get('url', '').startswith('https://'):
            errors.append(f'source without https url: {s.get("cite", "")[:40]}')
    return errors
