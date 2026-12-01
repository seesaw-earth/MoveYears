# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Video estimates for the neurological movement tests (EXPERIMENTAL — not validated on real recordings).

Mirrors MoveWell/Assessment/NeuroMeasures.swift. Recorded for the doctor and never scored: the numbers describe the
movement (how far, how fast, how regular, how it changed over the task); none is compared with a cut-off, and no
clinical scale (MDS-UPDRS, SARA, TETRAS) is computed. Every threshold in NEURO_PARAMS is an engineering prior.

  arm_exam       – arm drift (arms held out, palms up, eyes closed): how far each wrist sank and how far each palm
                   turned down; finger-to-nose with each arm: touches, time per touch, closest approach, jitter
  hand_moves     – finger tapping, hand opening and closing, turning the hand (pronation–supination), each hand:
                   count, rate, size, how the size changed from the first to the last third, rhythm, hesitations
                   (from the 21 hand points of Apple Vision, 2D)
  foot_moves     – toe tapping and leg lifts, each side, seated: the same measures
  tandem_walk    – heel-to-toe walking: steps, the gap between the front heel and the back toe, sideways placement
  heel_toe_walk  – walking on the toes, then on the heels: how high each heel (or forefoot) stayed off the floor
  The walk and the TUG add arm swing on each side and its asymmetry (measures.py).

Protocol sources: pronator drift (arms at 90°, palms up, eyes closed, 20–30 s; Bates' Guide); finger-to-nose (BARS,
SARA); finger tapping, hand movements, pronation–supination, toe tapping and leg agility as tasks of the
neurological examination, analysed from video as in Li 2018 and Islam 2023; tandem walking: correct heel-to-toe
steps out of 10 (Cohen 2018, FGA item 7); heel and toe walking (Metro North telehealth neurological examination).
"""
from __future__ import annotations
import math
from dataclasses import dataclass
from typing import Optional
from .series import (Series, Body, build_body, NAN, finite, sub, add, mul, dot, norm, unit, cross, mean, median,
                     percentile, std, smooth, odd_window, value_at, local_maxima, horizontal, unwrap_deg, fill_gaps)
from .measures import _foot_moves, PARAMS

NEURO_PARAMS = {
    'cycle_gap_s': 0.2,          # gaps up to this long are filled before the cycles are found
    'cycle_coverage': 0.6,       # share of a task's frames with the points needed
    'cycle_prominence': 0.3,     # a peak or trough stands out by this share of the task's range (5th–95th percentile)
    'cycle_min_separation_s': 0.12,  # peaks at least this far apart (movements up to about 8 per second)
    'cycle_smooth_s': 0.05,
    'hesitation_ratio': 2.0,     # an interval more than this × the median interval is a hesitation
    'drift_ref': (1.0, 3.0),     # seconds into the hold: the arms' starting position (after the eyes close)
    'drift_end_s': 3.0,          # the last seconds of the hold: their end position
    'drift_raised': -0.35,       # wrist below the shoulder by more than this × arm length: the arm is not held out
    'nose_smooth_s': 0.10,
    'nose_min_separation_s': 0.4,
    'nose_prominence': 0.4,
    'nose_approach_share': 0.6,  # jitter: the last 60 % (in time) of each approach to the nose
    'nose_jitter_half_s': 0.15,  # half the window of the quadratic fit
    'tap_floor_pct': 8.0,        # finger tapping, opening and closing: smaller ranges (× palm length) are no movement
    'turn_floor_deg': 15.0,      # turning the hand
    'toe_floor_m': 0.01,
    'leg_floor_m': 0.02,
    'leg_floor_2d': 0.04,        # 2D: × shin length
    'tandem_swing_speed': 0.25,  # leg lengths per second: heel-to-toe steps are slow
    'tandem_gap_m': 0.05,        # video tolerance for "heel to toe" (the standard allows 2 cm; video cannot see that)
    'tandem_lateral_m': 0.08,    # a foot landing this far to the side of the line walked is not in line
    'tandem_side_step_m': 0.12,  # … and this far, a step to the side
    'tandem_max_steps': 10,
    'heeltoe_still_speed': 0.15,  # leg lengths per second: the foot is on the floor
}
P = NEURO_PARAMS

HAND = ['wrist', 'thumbCMC', 'thumbMP', 'thumbIP', 'thumbTip', 'indexMCP', 'indexPIP', 'indexDIP', 'indexTip',
        'middleMCP', 'middlePIP', 'middleDIP', 'middleTip', 'ringMCP', 'ringPIP', 'ringDIP', 'ringTip',
        'littleMCP', 'littlePIP', 'littleDIP', 'littleTip']
HIDX = {n: i for i, n in enumerate(HAND)}


@dataclass
class HandSeries:
    """Apple Vision hand points: times, and per frame two hands (0 the person's left, 1 their right), 21 points each,
    (x × aspect, y) in units of the frame height, NaN where missing."""
    times: list
    pts: list            # T × 2 × 21 × (x, y)

    @property
    def count(self) -> int:
        return len(self.times)


# ---------------------------------------------------------------- repetitive movement

def cycles(times: list[float], x: list[float], t0: float, t1: float, floor: float,
           smooth_s: Optional[float] = None) -> dict:
    """A repetitive movement in x between t0 and t1: its peaks (one per movement) and the troughs between them.
    count, rate (Hz), mean size (peak minus the mean of its neighbouring troughs), how the size changed from the
    first to the last third (%), the coefficient of variation of the intervals between peaks, and the hesitations
    (intervals more than hesitation_ratio × the median). Sizes are in x's units."""
    out = {'flags': []}
    idx = [i for i in range(len(times)) if t0 <= times[i] <= t1]
    if len(idx) < 10:
        out['flags'].append('too_short')
        return out
    ts = [times[i] for i in idx]
    xs = fill_gaps([x[i] for i in idx], ts, P['cycle_gap_s'])
    have = sum(1 for v in xs if v == v)
    if have < P['cycle_coverage'] * len(xs):
        out['flags'].append('low_coverage')
        return out
    steps = [b - a for a, b in zip(ts, ts[1:]) if b > a]
    dt = median(steps)
    fps = 1.0 / dt if dt == dt and dt > 0 else NAN
    if not (fps == fps):
        out['flags'].append('too_short')
        return out
    xs = smooth(xs, odd_window(P['cycle_smooth_s'] if smooth_s is None else smooth_s, fps))
    lo, hi = percentile(xs, 5.0), percentile(xs, 95.0)
    rng = hi - lo
    if not (rng > floor):
        out['flags'].append('no_movement')
        out['count'] = 0
        return out
    prom = P['cycle_prominence'] * rng
    peaks = local_maxima(xs, ts, P['cycle_min_separation_s'], prom)
    troughs = local_maxima([-v for v in xs], ts, P['cycle_min_separation_s'], prom)
    # Alternate peaks and troughs: of two of a kind in a row, keep the more extreme (the earlier on a tie).
    ev = sorted([(i, 1) for i in peaks] + [(i, -1) for i in troughs])
    alt = []
    for i, kind in ev:
        if alt and alt[-1][1] == kind:
            j = alt[-1][0]
            if (kind == 1 and xs[i] > xs[j]) or (kind == -1 and xs[i] < xs[j]):
                alt[-1] = (i, kind)
            continue
        alt.append((i, kind))
    pk = [k for k in range(len(alt)) if alt[k][1] == 1]
    out['count'] = len(pk)
    if len(pk) < 2:
        out['flags'].append('too_few_movements')
        return out
    pt = [ts[alt[k][0]] for k in pk]
    out['rate_hz'] = (len(pt) - 1) / (pt[-1] - pt[0])
    amps = []
    for k in pk:
        nb = [xs[alt[m][0]] for m in (k - 1, k + 1) if 0 <= m < len(alt)]
        if nb:
            amps.append(xs[alt[k][0]] - sum(nb) / len(nb))
    if amps:
        out['size'] = mean(amps)
    if len(amps) >= 6:
        n3 = len(amps) // 3
        first, last = mean(amps[:n3]), mean(amps[len(amps) - n3:])
        if first > 0:
            out['size_change_pct'] = (last - first) / first * 100.0
    iv = [b - a for a, b in zip(pt, pt[1:])]
    if len(iv) >= 3:
        out['interval_cv'] = std(iv) / mean(iv)
        m = median(iv)
        out['hesitations'] = sum(1 for v in iv if v > P['hesitation_ratio'] * m)
    return out


def quadratic_fit(x: list[float], m: int) -> list[float]:
    """Savitzky–Golay smoothing (quadratic, 2m + 1 points, even sampling): NaN where the window has a gap."""
    n = len(x)
    den = (2 * m + 1) * (4 * m * m + 4 * m - 3)
    w = [(3 * (3 * m * m + 3 * m - 1) - 15 * j * j) / den for j in range(-m, m + 1)]
    out = [NAN] * n
    for i in range(m, n - m):
        acc = 0.0
        ok = True
        for j in range(-m, m + 1):
            v = x[i + j]
            if not (v == v):
                ok = False
                break
            acc += w[j + m] * v
        if ok:
            out[i] = acc
    return out


def _scaled(c: dict, k: float) -> dict:
    """The size in other units (× k)."""
    if 'size' in c:
        c['size'] = c['size'] * k
    return c


def _window(seg: dict) -> tuple[float, float]:
    return seg['start'], seg['start'] + seg['planned']


# ---------------------------------------------------------------- arm drift and finger-to-nose

def _drift(b: Body, side: str, t0: float, t1: float) -> dict:
    s = b.s
    times = s.times
    k = side[0]
    sh, el, wr = b.j[k + 'Shoulder'], b.j[k + 'Elbow'], b.j[k + 'Wrist']
    out = {'flags': []}
    a0, a1 = t0 + P['drift_ref'][0], t0 + P['drift_ref'][1]
    e0 = t1 - P['drift_end_s']
    ref = [i for i in range(s.count) if a0 <= times[i] <= a1 and finite(sh[i]) and finite(wr[i])]
    end = [i for i in range(s.count) if e0 <= times[i] <= t1 and finite(sh[i]) and finite(wr[i])]
    if len(ref) < 3 or len(end) < 3:
        out['flags'].append('low_coverage')
        return out
    arm = median([norm(sub(wr[i], sh[i])) for i in ref + end])
    ls, rs = b.j['lShoulder'], b.j['rShoulder']
    widths = [norm(sub(ls[i], rs[i])) for i in ref + end if finite(ls[i]) and finite(rs[i])]
    width = median(widths) if widths else NAN
    h_ref = median([dot(sub(wr[i], sh[i]), b.up) for i in ref])
    h_end = median([dot(sub(wr[i], sh[i]), b.up) for i in end])
    if not (arm > 0) or not (width > 0):
        out['flags'].append('low_coverage')
        return out
    if h_ref / arm < P['drift_raised']:
        out['flags'].append('arm_not_held_out')
    drop = h_ref - h_end
    # In shoulder widths (a frontal picture foreshortens an arm held out towards the phone).
    out['drop_pct'] = drop / width * 100.0
    if s.metric:
        out['drop_cm'] = drop * 100.0
    # The turn of the palm about the forearm: the line from the little-finger knuckle to the index knuckle (3D).
    ib, pb = b.j[k + 'IndexBase'], b.j[k + 'PinkyBase']

    def across(i):
        if not (finite(ib[i]) and finite(pb[i]) and finite(el[i]) and finite(wr[i])):
            return None, None
        a = unit(sub(wr[i], el[i]))
        v = sub(ib[i], pb[i])
        w = sub(v, mul(a, dot(v, a)))
        if norm(w) < 1e-9 or not finite(a):
            return None, None
        return a, unit(w)

    wr_ref = [across(i)[1] for i in ref]
    wr_ref = [w for w in wr_ref if w is not None]
    if len(wr_ref) >= 3:
        w0 = unit((mean([w[0] for w in wr_ref]), mean([w[1] for w in wr_ref]), mean([w[2] for w in wr_ref])))
        angles = []
        for i in end:
            a, w = across(i)
            if a is None:
                continue
            w0p = sub(w0, mul(a, dot(w0, a)))
            if norm(w0p) < 1e-9:
                continue
            w0p = unit(w0p)
            angles.append(math.degrees(math.atan2(dot(cross(w0p, w), a), dot(w0p, w))))
        if len(angles) >= 3:
            ang = median(angles)
            # About the forearm pointing forward, the right palm turns down by a negative turn, the left by a positive
            # one: pronation is positive either side.
            out['pronation_deg'] = -ang if side == 'right' else ang
    return out


def _finger_nose(b: Body, side: str, t0: float, t1: float) -> dict:
    s = b.s
    times = s.times
    k = side[0]
    out = {'flags': []}
    tip = b.j[k + 'IndexTip']
    point = 'index'
    if not any(finite(tip[i]) for i in range(s.count) if t0 <= times[i] <= t1):
        tip, point = b.j[k + 'Finger'], 'middle'
    if not any(finite(tip[i]) for i in range(s.count) if t0 <= times[i] <= t1):
        tip, point = b.j[k + 'Wrist'], 'wrist'
    out['point'] = point
    nose = b.j['nose']
    # 3D: metres; 2D: shoulder widths.
    scale = 1.0
    if not s.metric:
        sw = [norm(sub(b.j['lShoulder'][i], b.j['rShoulder'][i])) for i in range(s.count)
              if t0 <= times[i] <= t1 and finite(b.j['lShoulder'][i]) and finite(b.j['rShoulder'][i])]
        scale = median(sw) if sw else NAN
        if not (scale > 0):
            out['flags'].append('low_coverage')
            return out
    d = [norm(sub(tip[i], nose[i])) / scale if finite(tip[i]) and finite(nose[i]) else NAN for i in range(s.count)]
    idx = [i for i in range(s.count) if t0 <= times[i] <= t1]
    if len(idx) < 10:
        out['flags'].append('too_short')
        return out
    ts = [times[i] for i in idx]
    ds = fill_gaps([d[i] for i in idx], ts, P['cycle_gap_s'])
    if sum(1 for v in ds if v == v) < P['cycle_coverage'] * len(ds):
        out['flags'].append('low_coverage')
        return out
    fps = b.fps
    ds = smooth(ds, odd_window(P['nose_smooth_s'], fps))
    rng = percentile(ds, 95.0) - percentile(ds, 5.0)
    if not (rng > (0.1 if s.metric else 0.3)):
        out['flags'].append('no_movement')
        out['touches'] = 0
        return out
    touches = local_maxima([-v for v in ds], ts, P['nose_min_separation_s'], P['nose_prominence'] * rng)
    outs = local_maxima(ds, ts, P['nose_min_separation_s'], P['nose_prominence'] * rng)
    out['touches'] = len(touches)
    if len(touches) >= 2:
        tt = [ts[i] for i in touches]
        out['time_per_touch_s'] = median([b2 - a2 for a2, b2 in zip(tt, tt[1:])])
    if touches:
        closest = median([ds[i] for i in touches])
        if s.metric:
            out['closest_cm'] = closest * 100.0
        else:
            out['closest_pct'] = closest * 100.0
    # Jitter: the hand's wobble around a local quadratic fit of its path in the last part of each approach to the
    # nose (a fit, not an average, so the curve of the path itself adds little).
    half = max(2, int(round(P['nose_jitter_half_s'] * fps)))
    dims = 3 if s.is3d else 2
    cols = [fill_gaps([tip[i][c] for i in idx], ts, P['cycle_gap_s']) for c in range(dims)]
    sm = [quadratic_fit(col, half) for col in cols]
    res = []
    for q in touches:
        prev = [o for o in outs if o < q]
        if not prev:
            continue
        a = ts[prev[-1]]
        start = ts[q] - P['nose_approach_share'] * (ts[q] - a)
        for i in range(len(idx)):
            if start <= ts[i] <= ts[q]:
                r2 = 0.0
                ok = True
                for c in range(dims):
                    v = cols[c][i] - sm[c][i]
                    if not (v == v):
                        ok = False
                        break
                    r2 += v * v
                if ok:
                    res.append(r2)
    if len(res) >= 5:
        rms = math.sqrt(sum(res) / len(res))
        if s.metric:
            out['jitter_mm'] = rms * 1000.0
        else:
            out['jitter_pct'] = rms / scale * 100.0
    return out


def arm_exam(s: Series, segments: list[dict]) -> dict:
    """The arm-drift hold (both arms) and finger-to-nose with each arm, in the windows the app timed."""
    b = build_body(s)
    out = {'measure': 'arm_exam', 'ok': False, 'flags': [], 'params': 'v1', 'drift': {}, 'finger_nose': {}}
    if not (b.fps == b.fps):
        out['flags'].append('low_coverage')
        return out
    for seg in segments:
        t0, t1 = _window(seg)
        if seg['task'] == 'drift':
            for side in ('left', 'right'):
                out['drift'][side] = _drift(b, side, t0, t1)
        elif seg['task'] == 'finger_nose' and seg.get('side') in ('left', 'right'):
            out['finger_nose'][seg['side']] = _finger_nose(b, seg['side'], t0, t1)
    ok_drift = any('drop_pct' in v for v in out['drift'].values())
    ok_nose = any(v.get('touches', 0) > 0 for v in out['finger_nose'].values())
    out['ok'] = ok_drift or ok_nose
    if not segments:
        out['flags'].append('no_segments')
    return out


# ---------------------------------------------------------------- hand movements (Apple Vision hand points)

def _hand_signal(h: HandSeries, slot: int, task: str, t0: float, t1: float) -> tuple[list[float], float]:
    """The task's signal per frame (NaN without the points) and the palm length (wrist to middle knuckle)."""
    def pt(i, name):
        p = h.pts[i][slot][HIDX[name]]
        return p if p[0] == p[0] and p[1] == p[1] else None

    def dist(p, q):
        return math.hypot(p[0] - q[0], p[1] - q[1])

    palms = []
    for i in range(h.count):
        if t0 <= h.times[i] <= t1:
            w, m = pt(i, 'wrist'), pt(i, 'middleMCP')
            if w and m:
                palms.append(dist(w, m))
    palm = median(palms) if palms else NAN
    x = []
    for i in range(h.count):
        v = NAN
        if task == 'finger_tap':
            a, c = pt(i, 'thumbTip'), pt(i, 'indexTip')
            if a and c and palm > 0:
                v = dist(a, c) / palm * 100.0
        elif task == 'open_close':
            w = pt(i, 'wrist')
            tips = [pt(i, n) for n in ('indexTip', 'middleTip', 'ringTip', 'littleTip')]
            if w and all(tips) and palm > 0:
                v = sum(dist(w, q) for q in tips) / 4.0 / palm * 100.0
        elif task == 'pron_sup':
            a, c = pt(i, 'indexMCP'), pt(i, 'littleMCP')
            if a and c:
                v = math.degrees(math.atan2(a[1] - c[1], a[0] - c[0]))
        x.append(v)
    if task == 'pron_sup':
        x = unwrap_deg(x)
    return x, palm


def hand_moves(h: HandSeries, segments: list[dict]) -> dict:
    """Finger tapping, opening and closing the hand, and turning it, for each hand, in the windows the app timed.
    Sizes: finger tapping and opening–closing in % of the palm length (wrist to middle knuckle); turning in degrees
    (the line across the knuckles in the picture: the forearm points at the phone)."""
    out = {'measure': 'hand_moves', 'ok': False, 'flags': [], 'params': 'v1', 'tasks': []}
    for seg in segments:
        task, side = seg['task'], seg.get('side')
        if task not in ('finger_tap', 'open_close', 'pron_sup') or side not in ('left', 'right'):
            continue
        t0, t1 = _window(seg)
        x, palm = _hand_signal(h, 0 if side == 'left' else 1, task, t0, t1)
        floor = P['turn_floor_deg'] if task == 'pron_sup' else P['tap_floor_pct']
        c = cycles(h.times, x, t0, t1, floor)
        c['task'] = task
        c['side'] = side
        c['unit'] = 'deg' if task == 'pron_sup' else 'pct_palm'
        out['tasks'].append(c)
    out['ok'] = any(c.get('count', 0) >= 2 for c in out['tasks'])
    if not out['tasks']:
        out['flags'].append('no_segments')
    return out


# ---------------------------------------------------------------- toe tapping and leg lifts (seated)

def foot_moves(s: Series, segments: list[dict]) -> dict:
    """Toe tapping (heel down, forefoot up and down) and leg lifts (the foot raised and put down), each side.
    Toe tapping needs the 3D track's heel and toe points; leg lifts use the ankle (2D: in shin lengths)."""
    b = build_body(s)
    out = {'measure': 'foot_moves', 'ok': False, 'flags': [], 'params': 'v1', 'tasks': []}
    for seg in segments:
        task, side = seg['task'], seg.get('side')
        if task not in ('toe_tap', 'leg_agility') or side not in ('left', 'right'):
            continue
        t0, t1 = _window(seg)
        k = side[0]
        c = {'flags': []}
        if task == 'toe_tap':
            toe, heel = b.j[k + 'Toe'], b.j[k + 'Heel']
            if not s.metric or not any(finite(toe[i]) and finite(heel[i]) for i in range(s.count) if t0 <= s.times[i] <= t1):
                c['flags'].append('needs_3d')
            else:
                x = [dot(sub(toe[i], heel[i]), b.up) if finite(toe[i]) and finite(heel[i]) else NAN for i in range(s.count)]
                c = _scaled(cycles(s.times, x, t0, t1, P['toe_floor_m']), 100.0)
                c['unit'] = 'cm'
        else:
            ank, knee = b.j[k + 'Ankle'], b.j[k + 'Knee']
            x = [dot(ank[i], b.up) if finite(ank[i]) else NAN for i in range(s.count)]
            if s.metric:
                c = _scaled(cycles(s.times, x, t0, t1, P['leg_floor_m']), 100.0)
                c['unit'] = 'cm'
            else:
                sh = [norm(sub(knee[i], ank[i])) for i in range(s.count)
                      if t0 <= s.times[i] <= t1 and finite(knee[i]) and finite(ank[i])]
                shin = median(sh) if sh else NAN
                if not (shin > 0):
                    c['flags'].append('low_coverage')
                else:
                    c = _scaled(cycles(s.times, [v / shin for v in x], t0, t1, P['leg_floor_2d']), 100.0)
                    c['unit'] = 'pct_shin'
        c['task'] = task
        c['side'] = side
        out['tasks'].append(c)
    out['ok'] = any(c.get('count', 0) >= 2 for c in out['tasks'])
    if not out['tasks']:
        out['flags'].append('no_segments')
    return out


# ---------------------------------------------------------------- heel-to-toe walking

def _walk_direction(b: Body, t0: float, t1: float):
    """Unit horizontal direction of the pelvis from t0 to t1 (None if it moved under 0.3 leg lengths)."""
    times = b.s.times
    sel = [i for i in range(b.s.count) if t0 <= times[i] <= t1 and finite(b.hip[i])]
    if len(sel) < 6:
        return None
    n = max(3, len(sel) // 10)
    a = [horizontal(b, b.hip[i]) for i in sel[:n]]
    c = [horizontal(b, b.hip[i]) for i in sel[len(sel) - n:]]
    d = (median([p[0] for p in c]) - median([p[0] for p in a]), median([p[1] for p in c]) - median([p[1] for p in a]))
    dn = math.hypot(d[0], d[1])
    if not (dn > 0.3 * b.leg_length):
        return None
    return (d[0] / dn, d[1] / dn)


def tandem_walk(s: Series, cue: Optional[float] = None, end: Optional[float] = None) -> dict:
    """Ten heel-to-toe steps (3D): for each landing, the gap from the front heel to the back toe along the walk and
    how far to the side the front foot landed. `close_steps`: landings within the video's tolerance."""
    b = build_body(s)
    out = {'measure': 'tandem_walk', 'ok': False, 'flags': [], 'params': 'v1'}
    times = s.times
    if not (b.leg_length > 0) or not (b.fps == b.fps):
        out['flags'].append('low_coverage')
        return out
    t0 = cue if cue is not None else times[0]
    t1 = end if end is not None else times[-1]
    if not s.is3d:
        # From the front, a 2D picture hardly shows the feet moving along the walk.
        out['flags'].append('needs_3d')
        return out
    lands = [m for m in _foot_moves(b, t0, t1, swing=P['tandem_swing_speed']) if m[1] >= t0]
    lands = lands[:P['tandem_max_steps']]
    out['steps'] = len(lands)
    if len(lands) >= 2:
        out['time_s'] = lands[-1][1] - t0
    u = _walk_direction(b, t0, t1)
    if u is None:
        out['flags'].append('walked_too_little')
        return out
    w = (-u[1], u[0])                   # across the walk (horizontal)
    gaps, lats = [], []
    hz = {}
    for k in ('l', 'r'):
        for name in ('Ankle', 'Heel', 'Toe'):
            pts = [horizontal(b, p) if finite(p) else (NAN, NAN) for p in b.j[k + name]]
            hz[k + name] = ([p[0] for p in pts], [p[1] for p in pts])

    def at(name, t):
        return value_at(times, hz[name][0], t), value_at(times, hz[name][1], t)

    for lift, land in lands:
        # The foot that landed: the one that moved more between lift and landing.
        moved = {}
        for k in ('l', 'r'):
            a, c = at(k + 'Ankle', lift), at(k + 'Ankle', land)
            moved[k] = math.hypot(c[0] - a[0], c[1] - a[1])
        if not (moved['l'] == moved['l'] and moved['r'] == moved['r']):
            continue
        f, o = ('l', 'r') if moved['l'] >= moved['r'] else ('r', 'l')
        t = land + 0.1
        heel, toe, af = at(f + 'Heel', t), at(o + 'Toe', t), at(f + 'Ankle', t)
        if not all(v == v for v in heel + toe + af):
            continue
        gaps.append((heel[0] - toe[0]) * u[0] + (heel[1] - toe[1]) * u[1])
        lats.append(af[0] * w[0] + af[1] * w[1])
    if gaps:
        # Sideways from the line walked: the landings' median position across the walk.
        line = median(lats)
        side = [v - line for v in lats]
        out['gap_cm'] = median(gaps) * 100.0
        out['largest_gap_cm'] = max(gaps) * 100.0
        out['sideways_cm'] = median([abs(v) for v in side]) * 100.0
        out['side_steps'] = sum(1 for v in side if abs(v) > P['tandem_side_step_m'])
        out['close_steps'] = sum(1 for g, l in zip(gaps, side)
                                 if g <= P['tandem_gap_m'] and abs(l) <= P['tandem_lateral_m'])
        out['ok'] = True
    else:
        out['flags'].append('steps_not_found')
    return out


# ---------------------------------------------------------------- walking on the toes and on the heels

def heel_toe_walk(s: Series, segments: list[dict]) -> dict:
    """Toe walking: how high each heel stays above its toe while the foot is on the floor; heel walking: how high
    each forefoot stays above its heel. Relative to the foot standing flat before the first task when the video
    shows that (3D only)."""
    b = build_body(s)
    out = {'measure': 'heel_toe_walk', 'ok': False, 'flags': [], 'params': 'v1', 'tasks': []}
    times = s.times
    if not s.is3d or not any(finite(b.j['lHeel'][i]) for i in range(s.count)):
        out['flags'].append('needs_3d')
        return out
    if not (b.leg_length > 0) or not (b.fps == b.fps):
        out['flags'].append('low_coverage')
        return out
    first = min((seg['start'] for seg in segments), default=None)
    win = odd_window(PARAMS['foot_smooth_s'], b.fps)

    def lift(k, i, toes):
        heel, toe = b.j[k + 'Heel'][i], b.j[k + 'Toe'][i]
        if not (finite(heel) and finite(toe)):
            return NAN
        return dot(sub(heel, toe), b.up) if toes else dot(sub(toe, heel), b.up)

    def still(k):
        xy = [horizontal(b, p) if finite(p) else (NAN, NAN) for p in b.j[k + 'Ankle']]
        xs = smooth([p[0] for p in xy], win)
        ys = smooth([p[1] for p in xy], win)
        sp = [NAN] * s.count
        for i in range(2, s.count - 2):
            a, c = i - 2, i + 2
            if xs[a] == xs[a] and xs[c] == xs[c] and ys[a] == ys[a] and ys[c] == ys[c] and times[c] > times[a]:
                sp[i] = math.hypot(xs[c] - xs[a], ys[c] - ys[a]) / (times[c] - times[a]) / b.leg_length
        return sp

    speeds = {k: still(k) for k in ('l', 'r')}
    for seg in segments:
        task = seg['task']
        if task not in ('toe_walk', 'heel_walk'):
            continue
        t0, t1 = _window(seg)
        toes = task == 'toe_walk'
        res = {'task': task, 'flags': []}
        lands = [m for m in _foot_moves(b, t0, t1) if t0 <= m[1] <= t1]
        res['steps'] = len(lands)
        for side, k in (('left', 'l'), ('right', 'r')):
            vals = [lift(k, i, toes) for i in range(s.count)
                    if t0 <= times[i] <= t1 and speeds[k][i] == speeds[k][i] and speeds[k][i] < P['heeltoe_still_speed']]
            vals = [v for v in vals if v == v]
            if len(vals) < 5:
                res['flags'].append(side + '_not_seen')
                continue
            v = median(vals)
            if first is not None:
                flat = [lift(k, i, toes) for i in range(s.count) if times[i] < first]
                flat = [x for x in flat if x == x]
                if len(flat) >= 5:
                    v -= median(flat)
                elif 'no_flat_reference' not in res['flags']:
                    res['flags'].append('no_flat_reference')
            res[side + '_cm'] = v * 100.0
        out['tasks'].append(res)
    out['ok'] = any('left_cm' in r or 'right_cm' in r for r in out['tasks'])
    if not out['tasks']:
        out['flags'].append('no_segments')
    return out
