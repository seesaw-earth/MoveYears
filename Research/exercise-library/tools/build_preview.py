#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Write a browser preview of the app's exercise page with the motion data put in, as the app does.

The app's page (MoveWell/Features/Exercise/Library/exercise-library.html) carries no motion data: the app gives it
motions.json before it runs. A browser has no app, so this writes a copy with the same data set the same way
(window.__MW_LIBRARY__). The copy is for looking only and is not committed (preview/ is ignored): motions.json
stays the one copy to edit.

    python3 build_preview.py            # → Research/exercise-library/preview/exercise-library-preview.html
    open the file; add ?embed=1&lang=es&theme=dark&exercise=deskbreak_chin_tuck&ts=1.3 to see the in-app layout
"""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
LIB = ROOT / 'MoveWell/Features/Exercise/Library'
MARK = '<script>\n{\n\'use strict\';'


def build(out: Path) -> Path:
    page = (LIB / 'exercise-library.html').read_text(encoding='utf-8')
    data = json.loads((LIB / 'motions.json').read_text(encoding='utf-8'))
    assert page.count(MARK) == 1, 'the page script changed: update build_preview.py'
    inline = json.dumps(data, ensure_ascii=False, separators=(',', ':')).replace('</', '<\\/')
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(page.replace(MARK, f'<script>window.__MW_LIBRARY__ = {inline};</script>\n' + MARK, 1), encoding='utf-8')
    return out


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--out', type=Path, default=ROOT / 'Research/exercise-library/preview/exercise-library-preview.html')
    print(build(ap.parse_args().out))
