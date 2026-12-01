#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""After a new import from Desk Break: keep the Spanish texts already written.

The importer (import_desk_break_v02.py) writes English and Chinese only. This copies `es` for the name, description
and cue from the current motions.json into the new one, by exercise id, where the new one has none. Exercises that
are new still need their Spanish written by hand: check_library.py lists them.

    python3 carry_translations.py NEW_motions.json [--from CURRENT_motions.json] [--out OUT.json]
"""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
CURRENT = ROOT / 'MoveWell/Features/Exercise/Library/motions.json'

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument('new', type=Path)
ap.add_argument('--from', dest='old', type=Path, default=CURRENT)
ap.add_argument('--out', type=Path)
a = ap.parse_args()
old = {e['id']: e for e in json.loads(a.old.read_text(encoding='utf-8'))['exercises']}
new = json.loads(a.new.read_text(encoding='utf-8'))
carried = missing = 0
for e in new['exercises']:
    for field in ('name', 'description', 'cue'):
        if (e.get(field) or {}).get('es'):
            continue
        es = (old.get(e['id'], {}).get(field) or {}).get('es')
        if es:
            e[field]['es'] = es
            carried += 1
        else:
            missing += 1
(a.out or a.new).write_text(json.dumps(new, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
print(f'carried {carried} Spanish texts; {missing} still to write')
