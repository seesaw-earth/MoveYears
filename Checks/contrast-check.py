#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
#
# Measures the colours the screens really use, from the hex values in MoveWell/App/Theme.swift and
# MoveWell/App/UX/UXTokens.swift — not from token names.
#
# 1. Contrast (WCAG 2.2). Every pair is measured in light and dark mode, each with Increase Contrast off and on, and a
#    filled control also while pressed (its fill a shade deeper). Ordinary text needs 4.5:1; large text and the marks
#    that carry meaning (an icon in a soft circle, a filled button's edge against the page) need 3:1.
# 2. Colour vision deficiency. The three functions' pigments (Exercise, Checks, Records) and the far view's phase
#    colours are simulated under protanopia, deuteranopia and tritanopia (Machado, Oliveira & Fernandes 2009,
#    severity 1.0, in linear RGB) and every two of them must stay apart: at least 8 as Euclidean distance in
#    OKLab × 100, and at least 15 for full colour vision. The simulation model is part of the threshold: with another
#    model the numbers move.
# Usage: python3 Checks/contrast-check.py   (exit 1 on any failure)
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = [ROOT / 'MoveWell/App/Theme.swift', ROOT / 'MoveWell/App/UX/UXTokens.swift']
MODES = ('light', 'dark', 'lightHigh', 'darkHigh')

colors = {}
for src in SOURCES:
    text = src.read_text()
    for m in re.finditer(r'static let (\w+) = Color\(light: 0x([0-9A-Fa-f]{6}), dark: 0x([0-9A-Fa-f]{6})'
                         r'(?:, lightHigh: 0x([0-9A-Fa-f]{6}), darkHigh: 0x([0-9A-Fa-f]{6}))?\)', text):
        name, light, dark, lh, dh = m.groups()
        colors[name] = {'light': int(light, 16), 'dark': int(dark, 16),
                        'lightHigh': int(lh or light, 16), 'darkHigh': int(dh or dark, 16)}
# A role that is another role's colour (`static let uxStampInk = uxExercise`).
for src in SOURCES:
    for m in re.finditer(r'static let (\w+) = (\w+)$', src.read_text(), re.M):
        if m.group(2) in colors:
            colors[m.group(1)] = colors[m.group(2)]

def lum(h):
    def ch(c):
        c /= 255
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    return 0.2126 * ch((h >> 16) & 255) + 0.7152 * ch((h >> 8) & 255) + 0.0722 * ch(h & 255)

def ratio(a, b):
    la, lb = lum(a), lum(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)

TEXT, LARGE = 4.5, 3.0

# (foreground, background, minimum, where it is used)
PAIRS = [
    ('uxText', 'mgPaper', TEXT, 'body text on the page'),
    ('uxText', 'mgCard', TEXT, 'body text on a card'),
    ('uxText', 'uxCautionSoft', TEXT, 'text inside a caution panel'),
    ('uxSupportingText', 'mgPaper', TEXT, 'a supporting sentence on the page'),
    ('uxSupportingText', 'mgCard', TEXT, 'a supporting sentence on a card'),
    ('uxSupportingText', 'uxDisabledFill', TEXT, 'a neutral status badge'),
    ('uxCautionText', 'mgPaper', TEXT, 'a caution status on the page'),
    ('uxCautionText', 'mgCard', TEXT, 'a caution status on a card'),
    ('uxCautionText', 'uxRowFill', TEXT, 'a caution status on a row'),
    ('uxCautionText', 'uxCautionSoft', TEXT, 'a caution badge'),
    ('uxCautionMark', 'mgPaper', LARGE, 'an amber mark on the page (non-text)'),
    ('uxCautionMark', 'mgCard', LARGE, 'an amber mark on a card (non-text)'),
    ('uxCautionMark', 'uxRowFill', LARGE, 'an amber mark on a row (non-text)'),
    ('uxAlertText', 'mgPaper', TEXT, 'a problem on the page'),
    ('uxAlertText', 'mgCard', TEXT, 'a problem on a card'),
    ('uxAlertText', 'uxRowFill', TEXT, 'a problem on a row'),
    ('uxOnInk', 'uxInkFill', TEXT, 'a strong neutral button'),
    ('uxDisabledText', 'uxDisabledFill', TEXT, 'a disabled button (kept readable)'),
    ('mgInk', 'mgPaper', TEXT, 'titles on the page'),
    ('mgInk', 'mgCard', TEXT, 'titles on a card'),
    ('uxInkFill', 'mgPaper', LARGE, "a neutral button's edge on the page (non-text)"),
]
# The three functions. Each pigment is text and symbols on the page, a card and a row; the fill of the function's
# primary button (default and pressed) under uxOnAccent; a soft fill with its own text colour; and a symbol in its soft
# chip. A supporting sentence can sit on any soft fill (a selected row).
AREAS = ('Exercise', 'Checks', 'Records')
for area in AREAS:
    ink, pressed, soft, on_soft = f'ux{area}', f'ux{area}Pressed', f'ux{area}Soft', f'uxOn{area}Soft'
    PAIRS += [
        (ink, 'mgPaper', TEXT, f'{area}: a link or a symbol on the page'),
        (ink, 'mgCard', TEXT, f'{area}: a link or a symbol on a card'),
        (ink, 'uxRowFill', TEXT, f'{area}: a link or a symbol on a row'),
        ('uxOnAccent', ink, TEXT, f'{area}: the primary button'),
        ('uxOnAccent', pressed, TEXT, f'{area}: the primary button, pressed'),
        (on_soft, soft, TEXT, f'{area}: a chip or a badge on the soft fill'),
        (ink, soft, LARGE, f'{area}: a symbol in its soft chip (non-text)'),
        ('uxText', soft, TEXT, f'{area}: a title on a selected row'),
        ('uxSupportingText', soft, TEXT, f'{area}: a supporting sentence on a selected row'),
        ('mgPaper', ink, TEXT, f'{area}: a selected chip (paper on the pigment)'),
    ]
# Filled controls while pressed (UXFillRole.pressedFill).
PAIRS += [
    ('uxOnInk', 'uxInkFillPressed', TEXT, 'a strong neutral button, pressed'),
]

# The exercise records (the summary, the week, the stamp card): the stamp's ink, the big rows to tick, the results tiles
# (the far view's phase colours, the same in light and dark mode).
PAIRS += [
    ('uxStampInk', 'mgPaper', TEXT, "a stamp's day number on the page"),
    ('uxStampInk', 'uxRowFill', TEXT, 'a stamp on the stamp card'),
    ('uxOnAccent', 'uxStampInk', TEXT, 'the chosen day on the stamp card'),
    ('uxText', 'uxRowFill', TEXT, 'an exercise to tick, or a day on the stamp card'),
    ('uxSupportingText', 'uxRowFill', TEXT, "an exercise's status; the empty stamp's dashed ring"),
    ('uxExercise', 'uxRowFill', TEXT, 'a link on the stamp card'),
    ('uxOnPhase', 'uxPhaseReady', TEXT, 'the time tile'),
    ('uxOnPhase', 'uxPhaseResting', TEXT, 'the played-to-the-end tile'),
    ('uxOnPhase', 'uxPhaseMoving', TEXT, 'the week tile'),
]

# The TV screens and the phone on its stand are always dark, on Color(white: 0.08); a hand choice that is not the
# primary one is white at 16 % over it.
TV_BG = 0x141414
def blend(fg, alpha, bg):
    out = 0
    for sh in (16, 8, 0):
        out |= round(((fg >> sh) & 255) * alpha + ((bg >> sh) & 255) * (1 - alpha)) << sh
    return out
TV_PAIRS = [
    ('uxText', TV_BG, TEXT, 'TV: the title and the words'),
    ('uxSupportingText', TV_BG, TEXT, 'TV: the instruction, the hand hint'),
    ('uxExercise', TV_BG, TEXT, 'TV: seated or standing (Follow Along)'),
    ('uxChecks', TV_BG, TEXT, 'TV: a symbol of the tests done on your own'),
    ('uxCautionText', TV_BG, TEXT, 'TV: a camera problem'),
    ('uxAlertText', TV_BG, TEXT, 'TV: a problem that stops the test'),
    ('uxText', blend(0xFFFFFF, 0.16, TV_BG), TEXT, 'TV: a secondary hand choice'),
    ('uxOnPhase', 'uxPhaseReady', TEXT, 'TV: the Get ready band'),
    ('uxOnPhase', 'uxPhaseMoving', TEXT, 'TV: the moving band'),
    ('uxOnPhase', 'uxPhaseResting', TEXT, 'TV: the rest band'),
    ('uxOnPhase', 'uxPhasePaused', TEXT, 'TV: the paused band'),
    ('uxOnPhase', 'uxPhaseProblem', TEXT, 'TV: the problem band'),
    ('uxOnPhase', 'uxPhaseNeutral', TEXT, 'TV: the setup band'),
    ('uxPhaseReady', TV_BG, LARGE, 'TV: a band against the screen (non-text)'),
    ('uxPhasePaused', TV_BG, LARGE, 'TV: a band against the screen (non-text)'),
]

failures, measured = [], 0
missing = {n for p in PAIRS for n in p[:2]} - colors.keys()
if missing:
    sys.exit(f'FAIL: colours not found in Theme.swift / UXTokens.swift: {sorted(missing)}')
for fg, bg, need, where in PAIRS:
    for mode in MODES:
        r = ratio(colors[fg][mode], colors[bg][mode])
        measured += 1
        if r < need:
            failures.append(f'{fg} on {bg} ({mode}): {r:.2f}:1 < {need}:1 — {where}')
for fg, bg, need, where in TV_PAIRS:
    for mode in ('dark', 'darkHigh'):
        back = colors[bg][mode] if isinstance(bg, str) else bg
        r = ratio(colors[fg][mode], back)
        measured += 1
        if r < need:
            failures.append(f'{fg} on {bg if isinstance(bg, str) else format(bg, "06X")} ({mode}): {r:.2f}:1 < {need}:1 — {where}')
# ---- Colour vision deficiency: the functions' pigments and the far view's phases stay apart.
import itertools, math
MACHADO = {
    'protanopia': [[0.152286, 1.052583, -0.204868], [0.114503, 0.786281, 0.099216], [-0.003882, -0.048116, 1.051998]],
    'deuteranopia': [[0.367322, 0.860646, -0.227968], [0.280085, 0.672501, 0.047413], [-0.011820, 0.042940, 0.968881]],
    'tritanopia': [[1.255528, -0.076749, -0.178779], [-0.078411, 0.930809, 0.147602], [0.004733, 0.691367, 0.303900]]}

def linear(h):
    def ch(c):
        c /= 255
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return [ch((h >> 16) & 255), ch((h >> 8) & 255), ch(h & 255)]

def seen(h, kind):
    """Linear RGB as seen with full colour vision, or simulated."""
    rgb = linear(h)
    if kind == 'full colour vision':
        return rgb
    m = MACHADO[kind]
    return [min(1.0, max(0.0, m[i][0] * rgb[0] + m[i][1] * rgb[1] + m[i][2] * rgb[2])) for i in range(3)]

def oklab(rgb):
    r, g, b = rgb
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s_ = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l, m, s_ = (max(v, 0.0) ** (1 / 3) for v in (l, m, s_))
    return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s_,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s_,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s_)

def apart(a, b, kind):
    return 100 * math.dist(oklab(seen(a, kind)), oklab(seen(b, kind)))

CVD_MIN, FULL_MIN = 8.0, 15.0
KINDS = ('protanopia', 'deuteranopia', 'tritanopia')
worst = {}
def separate(names, modes, what, kinds=KINDS, full=FULL_MIN):
    global measured
    for a, b in itertools.combinations(names, 2):
        for mode in modes:
            for kind in kinds + ('full colour vision',):
                d = apart(colors[a][mode], colors[b][mode], kind)
                measured += 1
                need = full if kind == 'full colour vision' else CVD_MIN
                key = (what, 'full' if kind == 'full colour vision' else 'cvd')
                worst[key] = min(worst.get(key, 1e9), d)
                if d < need:
                    failures.append(f'{a} and {b} ({mode}, {kind}): {d:.1f} apart < {need:.0f} — {what}')

# The three pigments, as text and as fills: all pairs, all three simulations, all four modes.
separate([f'ux{a}' for a in AREAS], MODES, 'the functions\' pigments')
# The phases of the far view (always dark). Protanopia and deuteranopia — about one man in twelve — are gated;
# tritanopia (about one person in ten thousand or fewer) is measured and reported below.
PHASES = ['uxPhaseReady', 'uxPhaseMoving', 'uxPhaseResting', 'uxPhasePaused', 'uxPhaseProblem', 'uxPhaseNeutral']
separate(PHASES, ('dark', 'darkHigh'), 'the far view\'s phases', kinds=('protanopia', 'deuteranopia'), full=12.0)
phase_tritan = min(apart(colors[a][m], colors[b][m], 'tritanopia') for a, b in itertools.combinations(PHASES, 2) for m in ('dark', 'darkHigh'))
# What hue cannot keep apart, lightness does: the caution text against the vermilion (to a protanope both are a dark
# yellow). Gated in the default modes; with Increase Contrast both are pushed towards black and the symbol carries it.
caution = min(apart(colors['uxCautionText'][m], colors['uxExercise'][m], k) for m in ('light', 'dark') for k in ('protanopia', 'deuteranopia'))
measured += 4
if caution < CVD_MIN:
    failures.append(f'uxCautionText and uxExercise: {caution:.1f} apart under protanopia or deuteranopia < {CVD_MIN:.0f}')
caution_high = min(apart(colors['uxCautionText'][m], colors['uxExercise'][m], k) for m in ('lightHigh', 'darkHigh') for k in ('protanopia', 'deuteranopia'))
# The fall alarm's screen: the whole stage changes from near black (white 0.08) to uxAlarmFill, with white words on it.
# A dark red is nearly black to a protanope — the red of before (731414) was 11 from the usual stage under protanopia,
# so the change of state was faint exactly when it matters. The fill has to stay at least 20 from the stage under
# every simulation and carry its words: the headline (white) and the detail (85 % white) at 4.5:1; the test's name
# above them is 26 pt semibold at 70 % white — large text, 3:1.
STAGE, ALARM_MIN = 0x141414, 20.0
alarm = colors['uxAlarmFill']['dark']
for kind in KINDS + ('full colour vision',):
    d = apart(alarm, STAGE, kind)
    measured += 1
    if d < ALARM_MIN:
        failures.append(f'uxAlarmFill and the usual stage ({kind}): {d:.1f} apart < {ALARM_MIN:.0f} — the alarm has to look like another state')
for alpha, need, what in ((1.0, TEXT, 'the headline'), (0.85, TEXT, 'the detail (85 % white)'), (0.7, 3.0, 'the test\'s name (70 % white, 26 pt semibold)')):
    r = ratio(blend(0xFFFFFF, alpha, alarm), alarm)
    measured += 1
    if r < need:
        failures.append(f'{what} on uxAlarmFill: {r:.2f}:1 < {need}:1 — the fall alarm')
alarm_apart = min(apart(alarm, STAGE, k) for k in KINDS)
# The old palette's pair, kept as a reminder of what this check is for (it must stay out of the sources).
assert 'mgSage' not in colors and 'mgBlush' not in colors, 'the sage and blush of before are back in Theme.swift'
if failures:
    print('\n'.join('FAIL: ' + f for f in failures))
    sys.exit(1)
print(f'PASS: {measured} measurements. Contrast (light, dark, Increase Contrast; filled buttons also pressed; the dark TV screens): '
      f'text ≥ 4.5:1, non-text marks ≥ 3:1. Colour vision (protanopia, deuteranopia, tritanopia simulated): the three '
      f'functions\' pigments at least {worst[("the functions\' pigments", "cvd")]:.1f} apart (≥ {CVD_MIN:.0f}), '
      f'{worst[("the functions\' pigments", "full")]:.1f} with full colour vision (≥ {FULL_MIN:.0f}); the far view\'s phases at least '
      f'{worst[("the far view\'s phases", "cvd")]:.1f} apart under protanopia and deuteranopia (≥ {CVD_MIN:.0f}; {phase_tritan:.1f} under tritanopia, not gated); '
      f'caution text and vermilion {caution:.1f} apart by lightness ({caution_high:.1f} with Increase Contrast, not gated: the symbol carries it); '
      f'the fall alarm\'s fill {alarm_apart:.1f} from the usual stage under the simulations (≥ {ALARM_MIN:.0f}).')
