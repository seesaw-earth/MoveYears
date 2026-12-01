#!/bin/bash
# Runs a check script (default: Checks/linux/run.sh) in a throw-away copy of the tree in which the two expressions
# Swift 6.0.3 on Linux cannot type-check in reasonable time are split into typed steps (NeuroMeasures.swift
# `let w = (-m...m).map …`, HMRKinematics.swift's speed `map`), and L10n.ago does without RelativeDateTimeFormatter
# (not in Linux's Foundation). The app's own files are never changed: Xcode 27.2 compiles them as they are.
# Usage: Checks/linux/in-check-copy.sh [Checks/linux/<script>.sh]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="${1:-Checks/linux/run.sh}"
COPY="$(mktemp -d)/MoveWell"
trap 'rm -rf "$(dirname "$COPY")"' EXIT
mkdir -p "$COPY"
( cd "$ROOT" && tar --exclude=.git --exclude='*.mlpackage' --exclude='Research/*/preview' -cf - . ) | ( cd "$COPY" && tar -xf - )
python3 - "$COPY" <<'EOF'
import sys
from pathlib import Path
root = Path(sys.argv[1])
edits = [
    ('MoveWell/Assessment/NeuroMeasures.swift',
     'let w = (-m...m).map { j in Double(3 * (3 * m * m + 3 * m - 1) - 15 * j * j) / den }',
     'let w = (-m...m).map { (j: Int) -> Double in let a: Int = 3 * (3 * m * m + 3 * m - 1); let b: Int = 15 * j * j; return Double(a - b) / den }'),
    ('MoveWell/InstantHMR/HMRKinematics.swift',
     'return (0..<T).map { (gx[$0] * gx[$0] + gy[$0] * gy[$0] + gz[$0] * gz[$0]).squareRoot() }',
     'return (0..<T).map { (i: Int) -> Double in let a: Double = gx[i] * gx[i]; let b: Double = gy[i] * gy[i]; let c: Double = gz[i] * gz[i]; return (a + b + c).squareRoot() }'),
    # Linux's Foundation has no RelativeDateTimeFormatter; no check reads L10n.ago.
    ('MoveWell/Models/L10n.swift',
     '        let f = RelativeDateTimeFormatter()\n        f.locale = locale\n        f.dateTimeStyle = .named\n        f.unitsStyle = .full\n',
     '        struct NoFormatter { func localizedString(from c: DateComponents) -> String { "" } }\n        let f = NoFormatter()\n'),
]
for path, old, new in edits:
    p = root / path
    s = p.read_text()
    if old not in s:
        sys.exit(f'{path}: the expression to split has changed; update Checks/linux/in-check-copy.sh')
    p.write_text(s.replace(old, new, 1))
EOF
cd "$COPY"
bash "$SCRIPT"
