# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""The two touchscreen tests, measured by the phone itself (no camera). Mirrors MoveWell/Assessment/TouchMeasures.swift.

  taps    – two-target tapping: the index finger taps two circles in turn, as fast and as accurately as possible,
            for 30 s per hand (iMotor's two-target test; the BRAIN test's kinesia, akinesia and incoordination
            scores are the keyboard counterparts): taps, hits, alternation errors, rate, interval variability, how
            long the finger stays down, distance from the target centre, and the change from the first to the last
            10 s
  spiral  – tracing an Archimedean spiral with the index finger, from the centre outwards: time, speed, distance
            from the line, and any rhythmic wobble (dominant frequency and size, 3–12 Hz)

Lengths: the screen's points converted at mm_per_pt (iPhones show about 6.0–6.5 points per millimetre; the same
phone is used for comparisons). Recorded for the doctor and never scored.
"""
from __future__ import annotations
import math
from .series import NAN, mean, median, std, smooth, odd_window, percentile
from .measures import _psd

TOUCH_PARAMS = {
    'mm_per_pt': 0.16,
    'tap_part_s': 10.0,          # first and last 10 s, for the change over the test
    'spiral_rate_hz': 60.0,      # the trace is resampled at this rate for the rhythm
    'spiral_detrend_s': 0.5,
    'spiral_segment_s': 2.0,
    'spiral_band': (3.0, 12.0),
    'spiral_prominence': 5.0,
    'spiral_min_s': 2.0,
}
T = TOUCH_PARAMS


def taps(events: list[dict], targets: list[dict], duration: float, mm_per_pt: float = None) -> dict:
    """events: touches {down, up, x, y} (seconds from the start, screen points); targets: two circles {x, y, r}."""
    k = T['mm_per_pt'] if mm_per_pt is None else mm_per_pt
    out = {'measure': 'taps', 'flags': [], 'params': 'v1'}
    ev = sorted([e for e in events if 0.0 <= e['down'] <= duration], key=lambda e: (e['down'], e['up']))
    out['taps'] = len(ev)
    if not ev:
        out['flags'].append('no_taps')
        return out
    hits, which, dists = 0, [], []
    for e in ev:
        d = [math.hypot(e['x'] - t['x'], e['y'] - t['y']) for t in targets]
        j = 0 if d[0] <= d[1] else 1
        dists.append(d[j])
        inside = d[j] <= targets[j]['r']
        hits += 1 if inside else 0
        which.append(j if inside else -1)
    out['hits'] = hits
    out['misses'] = len(ev) - hits
    out['alternation_errors'] = sum(1 for a, b in zip(which, which[1:]) if a >= 0 and a == b)
    out['rate_hz'] = len(ev) / duration
    out['error_mm'] = mean(dists) * k
    dw = [e['up'] - e['down'] for e in ev if e['up'] >= e['down']]
    if dw:
        out['dwell_ms'] = mean(dw) * 1000.0
    iv = [b['down'] - a['down'] for a, b in zip(ev, ev[1:])]
    if len(iv) >= 2:
        out['interval_ms'] = mean(iv) * 1000.0
        out['interval_cv'] = std(iv) / mean(iv)
    if duration >= 2 * T['tap_part_s']:
        first = sum(1 for e in ev if e['down'] < T['tap_part_s'])
        last = sum(1 for e in ev if e['down'] >= duration - T['tap_part_s'])
        if first > 0:
            out['change_pct'] = (last - first) / first * 100.0
    return out


def _resample(t: list[float], x: list[float], rate: float) -> list[float]:
    """Linear interpolation at `rate` Hz from t[0] to t[-1] (t increasing)."""
    out = []
    n = int(math.floor((t[-1] - t[0]) * rate)) + 1
    j = 0
    for m in range(n):
        tm = t[0] + m / rate
        while j + 1 < len(t) - 1 and t[j + 1] < tm:
            j += 1
        a, b = t[j], t[j + 1]
        f = 0.0 if b <= a else max(0.0, min(1.0, (tm - a) / (b - a)))
        out.append(x[j] + (x[j + 1] - x[j]) * f)
    return out


def spiral(points: list[dict], template: dict, mm_per_pt: float = None) -> dict:
    """points: {t, x, y, stroke} in screen points; template: {cx, cy, a, turns, clockwise} with the line at radius
    a·θ (θ in radians from the centre, turning clockwise on the screen when `clockwise`)."""
    k = T['mm_per_pt'] if mm_per_pt is None else mm_per_pt
    out = {'measure': 'spiral', 'flags': [], 'params': 'v1'}
    pts = sorted(points, key=lambda p: p['t'])
    if len(pts) < 10:
        out['flags'].append('too_short')
        return out
    out['lifts'] = len(set(p.get('stroke', 0) for p in pts)) - 1
    dur = pts[-1]['t'] - pts[0]['t']
    out['duration_s'] = dur
    length = sum(math.hypot(b['x'] - a['x'], b['y'] - a['y']) for a, b in zip(pts, pts[1:])
                 if a.get('stroke', 0) == b.get('stroke', 0))
    out['length_mm'] = length * k
    if dur > 0:
        out['speed_mm_s'] = length * k / dur
    a = template['a']
    sign = 1.0 if template.get('clockwise', True) else -1.0
    ts, err, theta = [], [], []
    for p in pts:
        dx, dy = p['x'] - template['cx'], p['y'] - template['cy']
        r = math.hypot(dx, dy)
        # Screen y points down, so atan2(dy, dx) grows clockwise.
        th = sign * math.atan2(dy, dx)
        if th < 0:
            th += 2 * math.pi
        n = round((r / a - th) / (2 * math.pi))
        if n < 0:
            n = 0
        tu = th + 2 * math.pi * n
        ts.append(p['t'])
        theta.append(tu)
        err.append(r - a * tu)
    out['turns'] = (max(theta) - min(theta)) / (2 * math.pi)
    out['error_mm'] = mean([abs(e) for e in err]) * k
    out['error_sd_mm'] = std(err) * k
    if dur < T['spiral_min_s']:
        out['flags'].append('too_short')
        return out
    # Rhythm: the distance from the line, resampled evenly, with its slow trend removed.
    tt, ee = [], []
    for t, e in zip(ts, err):
        if tt and t <= tt[-1]:
            continue
        tt.append(t)
        ee.append(e)
    if len(tt) < 10:
        return out
    fs = T['spiral_rate_hz']
    x = _resample(tt, ee, fs)
    trend = smooth(x, odd_window(T['spiral_detrend_s'], fs))
    hp = [v - m for v, m in zip(x, trend)]
    nper = int(round(T['spiral_segment_s'] * fs))
    freqs, power = _psd(hp, fs, nper)
    lo, hi = T['spiral_band']
    band = [i for i in range(len(freqs)) if lo <= freqs[i] <= hi]
    if not band:
        return out
    kmax = band[0]
    for i in band:
        if power[i] > power[kmax]:
            kmax = i
    f0 = freqs[kmax]
    if 0 < kmax < len(power) - 1:
        a1, b1, c1 = power[kmax - 1], power[kmax], power[kmax + 1]
        den = a1 - 2 * b1 + c1
        if den != 0:
            f0 += 0.5 * (a1 - c1) / den * (freqs[1] - freqs[0])
    med = median([power[i] for i in band])
    prom = power[kmax] / med if med > 0 else NAN
    df = freqs[1] - freqs[0]
    pw = sum(power[i] for i in range(len(freqs)) if abs(freqs[i] - freqs[kmax]) <= 1.0) * df
    out['wobble_hz'] = f0
    out['wobble_prominence'] = prom
    out['wobble_rhythmic'] = prom == prom and prom >= T['spiral_prominence']
    out['wobble_mm'] = math.sqrt(pw) * k
    return out
