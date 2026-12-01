# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Synthetic recordings with a known answer for the neurological movement tests: the arm-drift hold and finger-to-
nose, the hand movements (as Apple Vision hand points), toe tapping and leg lifts, heel-to-toe walking, walking on
the toes and heels, and the two touchscreen tests. As in synth.py, they check that the analysers see what they
are meant to see, not that they are accurate on real people.
"""
from __future__ import annotations
import math
import random
from .series import NAN, IDX
from .synth import (Build, facing, pose, hand_points, seated_to_standing, camera, smoothstep, Footsteps, v_add,
                    v_sub, v_mul, v_cross, v_norm, v_unit, UP)
from .neuro import HandSeries, HAND


def ik2(a, c, l1, l2, pole):
    """Two-link chain from a to c: the middle joint, bending towards pole."""
    d = v_sub(c, a)
    L = max(abs(l1 - l2) + 1e-4, min(l1 + l2 - 1e-4, v_norm(d)))
    u = v_unit(d)
    x = (l1 * l1 - l2 * l2 + L * L) / (2 * L)
    h = math.sqrt(max(0.0, l1 * l1 - x * x))
    p = v_sub(pole, v_mul(u, sum(pole[k] * u[k] for k in range(3))))
    return v_add(v_add(a, v_mul(u, x)), v_mul(v_unit(p), h))


def set_arm(b: Build, js, side: str, elbow, wrist, v):
    """Places one arm (and its hand points) in a pose list."""
    js[IDX[side + 'Elbow']] = elbow
    js[IDX[side + 'Wrist']] = wrist
    js[IDX[side + 'Finger']] = v_add(wrist, v_mul(v_unit(v_sub(wrist, elbow)), b.hand))
    tip, ib, pb = hand_points(b, elbow, wrist, v)
    js[IDX[side + 'IndexTip']], js[IDX[side + 'IndexBase']], js[IDX[side + 'PinkyBase']] = tip, ib, pb


def rot(v, k, a):
    """v turned by a radians about the unit axis k (right-hand rule)."""
    c, s = math.cos(a), math.sin(a)
    kv = sum(k[i] * v[i] for i in range(3))
    return v_add(v_add(v_mul(v, c), v_mul(v_cross(k, v), s)), v_mul(k, kv * (1 - c)))


def arm_exam(H=1.65, fps=30.0, seed=21, drift_side='right', drop_cm=6.0, pronation_deg=25.0, reps=(5, 5),
             period=2.0, jitter_mm=(0.0, 0.0), jitter_hz=4.0, noise=0.004, drop=0.02, mode3d=True):
    """Seated facing the phone: arms raised in front, palms up; the drift hold (eyes closed) from 3 s for 20 s, one
    arm sinking by drop_cm and turning palm-down by pronation_deg over the hold; then finger-to-nose with the right
    arm (26–36 s) and the left (38–48 s), `reps` touches each, with an optional wobble near the nose."""
    b = Build(H)
    f = facing(-90.0)
    r = v_cross(f, UP)
    base = (0.0, 0.0, -2.0)
    hold0, hold1 = 3.0, 23.0
    nose_win = {'right': (26.0, 36.0), 'left': (38.0, 48.0)}
    segments = [{'task': 'drift', 'side': 'both', 'start': hold0, 'planned': 20.0},
                {'task': 'finger_nose', 'side': 'right', 'start': 26.0, 'planned': 10.0},
                {'task': 'finger_nose', 'side': 'left', 'start': 38.0, 'planned': 10.0}]
    arm_len = b.upper_arm + b.forearm
    times, frames = [], []
    for i in range(int(50.0 * fps)):
        t = i / fps
        pelvis, ankles, lean = seated_to_standing(b, base, f, 0.0)
        js = pose(b, pelvis, f, ankles, 2.0, arms='lap')
        raise_k = smoothstep((t - 1.0) / 1.2) * (1 - smoothstep((t - 23.5) / 1.0))
        for side, sign in (('l', -1.0), ('r', 1.0)):
            name = 'left' if side == 'l' else 'right'
            sh = js[IDX[side + 'Shoulder']]
            if raise_k > 0:
                k = smoothstep((t - hold0 - 2.0) / (hold1 - hold0 - 3.0)) if name == drift_side else 0.0
                dd = min(0.99, drop_cm / 100.0 * k / arm_len)
                dl = math.asin(dd)
                fwd = v_add(v_mul(f, math.cos(dl)), v_mul(UP, -math.sin(dl)))
                down = v_add(v_mul(UP, -0.97), v_mul(f, 0.24))
                dirn = v_unit(v_add(v_mul(fwd, raise_k), v_mul(down, 1 - raise_k)))
                elbow = v_add(sh, v_mul(dirn, b.upper_arm))
                wrist = v_add(elbow, v_mul(dirn, b.forearm))
                # Palm up: the index knuckle lateral; pronation turns it up (right arm: negative turn about forward).
                v = v_mul(r, sign)
                pr = math.radians(pronation_deg * k)
                v = rot(v, dirn, -pr if side == 'r' else pr)
                set_arm(b, js, side, elbow, wrist, v)
            win = nose_win[name]
            if win[0] - 1.2 <= t <= win[1] + 1.2:
                out_k = smoothstep((t - (win[0] - 1.2)) / 1.0) * (1 - smoothstep((t - win[1] - 0.2) / 1.0))
                lat = v_mul(r, sign)
                out_pos = v_add(sh, v_mul(lat, arm_len * 0.98))
                nose = js[IDX['nose']]
                n_reps = reps[0] if name == 'right' else reps[1]
                per = (win[1] - win[0]) / n_reps
                if win[0] <= t <= win[1]:
                    # From out (s = 0) at the window's start: touches at (k + 0.5) × per.
                    ph = (t - win[0]) / per
                    s = 0.5 - 0.5 * math.cos(2 * math.pi * ph)
                else:
                    s = 0.0
                pole = v_add(v_mul(UP, -1.0), v_mul(f, -0.3))
                # Where the wrist must be for the index tip to touch the nose (a few fixed-point steps).
                touch = v_add(nose, v_mul(lat, 0.95 * b.hand))
                for _ in range(4):
                    el = ik2(sh, touch, b.upper_arm, b.forearm, pole)
                    tip, _ib, _pb = hand_points(b, el, touch, f)
                    touch = v_add(touch, v_sub(v_add(nose, v_mul(f, 0.01)), tip))
                # Along a curve in front of the shoulder (a straight line would pass through the shoulder).
                ctrl = v_add(v_add(sh, v_mul(f, 0.5)), v_mul(lat, 0.35))
                wrist = v_add(v_add(v_mul(out_pos, (1 - s) ** 2), v_mul(ctrl, 2 * s * (1 - s))), v_mul(touch, s * s))
                jm = jitter_mm[0] if name == 'right' else jitter_mm[1]
                if jm > 0:
                    wrist = v_add(wrist, v_mul(UP, jm / 1000.0 * s ** 3 * math.sin(2 * math.pi * jitter_hz * t)))
                rest = js[IDX[side + 'Wrist']]
                wrist = v_add(v_mul(rest, 1 - out_k), v_mul(wrist, out_k))
                elbow = ik2(sh, wrist, b.upper_arm, b.forearm, pole)
                set_arm(b, js, side, elbow, wrist, f)
        frames.append(js)
        times.append(t)
    answer = {'drift_side': drift_side, 'drop_cm': drop_cm, 'pronation_deg': pronation_deg, 'reps': reps}
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), segments, answer


def foot_moves(H=1.65, fps=30.0, seed=22, toe=(2.5, 4.0, 0.0), leg=(1.5, 12.0, -0.4), weak_side='left',
               weak_k=0.5, noise=0.004, drop=0.02, mode3d=True):
    """Seated facing the phone: toe tapping (frequency Hz, forefoot rise cm, change over the window as a share)
    with the right then the left foot, then leg lifts (frequency, ankle rise cm, change). The weak side moves
    `weak_k` as far."""
    b = Build(H)
    f = facing(-90.0)
    base = (0.0, 0.0, -2.2)
    wins = [('toe_tap', 'right', 2.0), ('toe_tap', 'left', 14.0), ('leg_agility', 'right', 26.0),
            ('leg_agility', 'left', 38.0)]
    segments = [{'task': task, 'side': side, 'start': t0, 'planned': 10.0} for task, side, t0 in wins]
    times, frames = [], []
    for i in range(int(50.0 * fps)):
        t = i / fps
        pelvis, ankles, lean = seated_to_standing(b, base, f, 0.0)
        ankles = list(ankles)
        lift = {'l': 0.0, 'r': 0.0}
        toe_up = {'l': 0.0, 'r': 0.0}
        for task, side, t0 in wins:
            if not (t0 <= t <= t0 + 10.0):
                continue
            hz, amp, ch = toe if task == 'toe_tap' else leg
            k = weak_k if side == weak_side else 1.0
            a = amp / 100.0 * k * (1 + ch * (t - t0) / 10.0)
            h = a * (0.5 - 0.5 * math.cos(2 * math.pi * hz * (t - t0)))
            if task == 'toe_tap':
                toe_up[side[0]] = h
            else:
                lift[side[0]] = h
        for j, s_ in ((0, 'l'), (1, 'r')):
            ankles[j] = v_add(ankles[j], v_mul(UP, lift[s_]))
        js = pose(b, pelvis, f, (ankles[0], ankles[1]), 2.0, arms='lap')
        for s_ in ('l', 'r'):
            ank = js[IDX[s_ + 'Ankle']]
            js[IDX[s_ + 'Toe']] = v_add(v_add(ank, v_mul(f, 0.15)), v_mul(UP, -b.ankle_h + 0.01 + toe_up[s_]))
        frames.append(js)
        times.append(t)
    answer = {'toe_count': round(toe[0] * 10), 'leg_count': round(leg[0] * 10), 'weak_side': weak_side}
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), segments, answer


def tandem_walk(H=1.65, fps=30.0, seed=23, gaps_cm=(1, 2, 0, 1, 9, 2, 1, 0, 2, 1),
                lateral_cm=(0, 1, -1, 0, 2, -15, 1, 0, -1, 1), cue=1.0, step_s=1.2, noise=0.004, drop=0.02,
                mode3d=True):
    """Ten heel-to-toe steps towards the phone along a line; each landing has a gap from the front heel to the back
    toe (cm) and a sideways offset from the line (cm)."""
    b = Build(H)
    f = facing(-90.0)
    r = v_cross(f, UP)
    start = (0.0, 0.0, -6.2)
    left = v_add(v_add(start, v_mul(r, -b.hip_half)), (0, b.ankle_h, 0))
    right = v_add(v_add(start, v_mul(r, b.hip_half)), (0, b.ankle_h, 0))
    feet = Footsteps(left, right)
    pos = {-1: left, 1: right}
    side = 1
    t = cue + 0.5
    # The first step brings the right foot onto the line in front of the left toes.
    back = left
    lands = []
    for k, (g, l) in enumerate(zip(gaps_cm, lateral_cm)):
        # The heel lands gap cm in front of the back toe (heel 5 cm behind the ankle, toe 15 cm ahead), offset from
        # the line through the start's centre by the lateral amount.
        ahead = v_add(back, v_mul(f, 0.20 + g / 100.0))
        to = (start[0] + r[0] * l / 100.0, b.ankle_h, ahead[2])
        feet.add(side, t, t + 0.7 * step_s, to)
        lands.append(t + 0.7 * step_s)
        back = to
        pos[side] = to
        side = -side
        t += step_s
    end = t + 0.5
    dur = end + 1.0
    stand_y = b.ankle_h + (b.shank + b.thigh) * 0.98
    times, frames = [], []
    for i in range(int(dur * fps)):
        tt = i / fps
        la, ra = feet.foot(-1, tt, lift=0.04), feet.foot(1, tt, lift=0.04)
        mid = ((la[0] + ra[0]) / 2, 0.0, (la[2] + ra[2]) / 2)
        pelvis = v_add(mid, (0, stand_y, 0))
        frames.append(pose(b, pelvis, f, (la, ra), 2.0, arms='side'))
        times.append(tt)
    close = sum(1 for g, l in zip(gaps_cm, lateral_cm) if g <= 5 and abs(l) <= 8)
    side_steps = sum(1 for l in lateral_cm if abs(l) > 12)
    answer = {'steps': len(gaps_cm), 'close': close, 'side_steps': side_steps, 'cue': cue, 'end': end,
              'gap_median_cm': sorted(gaps_cm)[len(gaps_cm) // 2 - 1:len(gaps_cm) // 2 + 1]}
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), answer


def heel_toe_walk(H=1.65, fps=30.0, seed=24, toe_walk_cm=(5.0, 2.0), heel_walk_cm=(6.0, 6.0), steps=10,
                  step_s=0.9, noise=0.003, drop=0.02, mode3d=True):
    """Standing flat (0–2 s), then walking away from the phone on the toes (each heel this high above its toe, L, R),
    a turn, and back towards it on the heels (each forefoot this high above its heel)."""
    b = Build(H)
    away, toward = facing(90.0), facing(-90.0)
    start = (0.0, 0.0, -2.0)
    feet = Footsteps(v_add(v_add(start, v_mul(v_cross(away, UP), -b.hip_half)), (0, b.ankle_h, 0)),
                     v_add(v_add(start, v_mul(v_cross(away, UP), b.hip_half)), (0, b.ankle_h, 0)))
    t = 2.5
    side = 1
    g = start
    toes0 = t
    for k in range(steps):
        g = v_add(g, v_mul(away, 0.3))
        rr = v_cross(away, UP)
        feet.add(side, t, t + 0.6 * step_s, v_add(v_add(g, v_mul(rr, side * b.hip_half)), (0, b.ankle_h, 0)))
        side = -side
        t += step_s
    toes1 = t
    turn0, turn1 = t + 0.3, t + 1.5
    # Turn: the feet are placed facing the other way.
    rr = v_cross(toward, UP)
    feet.add(-1, turn0, turn0 + 0.5, v_add(v_add(g, v_mul(rr, -b.hip_half)), (0, b.ankle_h, 0)))
    feet.add(1, turn0 + 0.6, turn1, v_add(v_add(g, v_mul(rr, b.hip_half)), (0, b.ankle_h, 0)))
    t = turn1 + 0.8
    heels0 = t
    side = 1
    for k in range(steps):
        g = v_add(g, v_mul(toward, 0.28))
        feet.add(side, t, t + 0.6 * step_s, v_add(v_add(g, v_mul(rr, side * b.hip_half)), (0, b.ankle_h, 0)))
        side = -side
        t += step_s
    heels1 = t
    dur = t + 1.0
    segments = [{'task': 'toe_walk', 'side': 'both', 'start': toes0, 'planned': toes1 - toes0},
                {'task': 'heel_walk', 'side': 'both', 'start': heels0, 'planned': heels1 - heels0}]
    stand_y = b.ankle_h + (b.shank + b.thigh) * 0.98
    times, frames = [], []
    for i in range(int(dur * fps)):
        tt = i / fps
        fwd = away if tt < (turn0 + turn1) / 2 else toward
        la, ra = feet.foot(-1, tt, lift=0.05), feet.foot(1, tt, lift=0.05)
        pelvis = v_add(((la[0] + ra[0]) / 2, 0.0, (la[2] + ra[2]) / 2), (0, stand_y, 0))
        js = pose(b, pelvis, fwd, (la, ra), 2.0, arms='side')
        for j, s_ in ((0, 'l'), (1, 'r')):
            ank = js[IDX[s_ + 'Ankle']]
            heel_up = toe_walk_cm[j] / 100.0 if toes0 - 0.3 <= tt <= toes1 + 0.2 else 0.0
            toe_up = heel_walk_cm[j] / 100.0 if heels0 - 0.3 <= tt <= heels1 + 0.2 else 0.0
            js[IDX[s_ + 'Heel']] = v_add(v_add(ank, v_mul(fwd, -0.05)), v_mul(UP, -b.ankle_h + 0.01 + heel_up))
            js[IDX[s_ + 'Toe']] = v_add(v_add(ank, v_mul(fwd, 0.15)), v_mul(UP, -b.ankle_h + 0.01 + toe_up))
        frames.append(js)
        times.append(tt)
    answer = {'toe_walk_cm': toe_walk_cm, 'heel_walk_cm': heel_walk_cm, 'steps': steps}
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), segments, answer


# ---------------------------------------------------------------- hands (Apple Vision points, 2D)

def _hand(wrist, palm, k_open, tap, theta_deg, right):
    """21 points of a hand held up (fingers pointing up in the picture): palm length `palm`, fingers opened by
    k_open (0 fist, 1 open), the thumb–index tip distance `tap` (palm lengths), the knuckle line turned by theta."""
    s = 1.0 if right else -1.0
    wx, wy = wrist
    th = math.radians(theta_deg)
    cx, cy = wx, wy - palm
    out = {'wrist': (wx, wy)}
    # Knuckles along a line through the middle knuckle, turned by theta.
    for name, off in (('indexMCP', 0.45), ('middleMCP', 0.0), ('ringMCP', -0.42), ('littleMCP', -0.8)):
        out[name] = (cx + s * off * palm * 0.55 * math.cos(th), cy + s * off * palm * 0.55 * math.sin(th))
    for finger, length in (('index', 0.85), ('middle', 0.95), ('ring', 0.88), ('little', 0.7)):
        mx, my = out[finger + 'MCP']
        L = palm * length * (0.25 + 0.75 * k_open)
        for j, part in enumerate(('PIP', 'DIP', 'Tip')):
            q = (j + 1) / 3.0
            out[finger + part] = (mx, my - L * q)
    out['thumbCMC'] = (wx + s * 0.25 * palm, wy - 0.25 * palm)
    out['thumbMP'] = (wx + s * 0.5 * palm, wy - 0.5 * palm)
    out['thumbIP'] = (wx + s * 0.6 * palm, wy - 0.75 * palm)
    it = out['indexTip']
    out['thumbTip'] = (it[0] + s * 0.05 * palm, it[1] + tap * palm)
    return [out[n] for n in HAND]


def hand_moves(fps=60.0, seed=25, tasks=(('finger_tap', 'right', 3.0, 1.0, -0.3), ('finger_tap', 'left', 2.0, 0.6, 0.0),
                                         ('open_close', 'right', 1.5, 1.0, 0.0), ('open_close', 'left', 1.2, 0.8, -0.4),
                                         ('pron_sup', 'right', 1.5, 70.0, 0.0), ('pron_sup', 'left', 1.0, 50.0, 0.0)),
               window_s=10.0, gap_s=3.0, palm=0.07, noise=0.0015, drop=0.02):
    """Apple Vision-like hand points (frame-height units) for each task: (task, side, Hz, size, change over the
    window as a share). Finger tapping: the thumb–index distance swings by `size` palm lengths; opening–closing:
    from fist to `size` open; turning: the knuckle line by ±size/2 degrees."""
    rng = random.Random(seed)
    segments, t0 = [], 1.0
    for task, side, hz, size, ch in tasks:
        segments.append({'task': task, 'side': side, 'start': t0, 'planned': window_s})
        t0 += window_s + gap_s
    dur = t0
    times, pts = [], []
    for i in range(int(dur * fps)):
        t = i / fps
        row = []
        for slot, right in ((0, False), (1, True)):
            wrist = (0.35 if right else 0.75, 0.62)
            k_open, tap, theta = 1.0, 0.9, 0.0
            active = False
            for (task, side, hz, size, ch), seg in zip(tasks, segments):
                if side != ('right' if right else 'left') or not (seg['start'] - 1.0 <= t <= seg['start'] + window_s + 1.0):
                    continue
                active = True
                u = max(0.0, min(window_s, t - seg['start']))
                a = size * (1 + ch * u / window_s)
                c = 0.5 - 0.5 * math.cos(2 * math.pi * hz * u)
                if task == 'finger_tap':
                    tap = 0.05 + a * c
                elif task == 'open_close':
                    k_open = a * c
                else:
                    theta = a / 2 * math.sin(2 * math.pi * hz * u)
            if not active:
                wrist = (wrist[0], 0.95)          # resting low on the thigh
            if rng.random() < drop:
                row.append([(NAN, NAN)] * len(HAND))
                continue
            p = _hand(wrist, palm, k_open, tap, theta, right)
            row.append([(x + rng.gauss(0, noise), y + rng.gauss(0, noise)) for x, y in p])
        pts.append(row)
        times.append(t)
    answer = [{'task': task, 'side': side, 'count': round(hz * window_s), 'hz': hz, 'size': size, 'change': ch}
              for task, side, hz, size, ch in tasks]
    return HandSeries(times=times, pts=pts), segments, answer


# ---------------------------------------------------------------- touchscreen

def taps(seed=26, duration=30.0, interval=0.28, slow_to=0.36, sd_pt=9.0, dwell=0.09, miss_every=17,
         repeat_at=(40,), width=844.0, height=390.0):
    """Two-target tapping on a phone on its side: the finger alternates between two circles, slowing from
    `interval` to `slow_to` seconds; every miss_every-th tap lands outside; taps listed in repeat_at go to the same
    target as the one before."""
    rng = random.Random(seed)
    targets = [{'x': width * 0.2, 'y': height * 0.5, 'r': 45.0}, {'x': width * 0.8, 'y': height * 0.5, 'r': 45.0}]
    events, t, k, side = [], 0.4, 0, 0
    while t < duration:
        tg = targets[side]
        if miss_every and k % miss_every == miss_every - 1:
            x, y = tg['x'] + 80.0, tg['y']
        else:
            x, y = tg['x'] + rng.gauss(0, sd_pt), tg['y'] + rng.gauss(0, sd_pt)
        events.append({'down': t, 'up': t + dwell + rng.uniform(-0.02, 0.02), 'x': x, 'y': y})
        k += 1
        if k not in repeat_at:
            side = 1 - side
        t += interval + (slow_to - interval) * t / duration + rng.uniform(-0.02, 0.02)
    return events, targets


def spiral(seed=27, turns=3.0, a=12.0, cx=195.0, cy=300.0, seconds=12.0, rate=120.0, wobble_hz=5.5,
           wobble_mm=0.6, mm_per_pt=0.16, lifts=1):
    """A finger tracing the spiral r = a·θ clockwise from the centre at an even speed, wobbling across the line at
    wobble_hz by ±wobble_mm, lifted `lifts` times briefly."""
    rng = random.Random(seed)
    tot = turns * 2 * math.pi
    # Even speed along the line: arc length ≈ a·θ²/2.
    L = a * tot * tot / 2
    pts = []
    n = int(seconds * rate)
    stroke = 0
    breaks = [seconds * (k + 1) / (lifts + 1) for k in range(lifts)]
    for i in range(n):
        t = max(0.0, i / rate + rng.uniform(-0.001, 0.001))
        if any(b0 <= t < b0 + 0.15 for b0 in breaks):
            continue
        stroke = sum(1 for b0 in breaks if t >= b0 + 0.15)
        s = L * t / seconds
        th = math.sqrt(2 * s / a)
        r = a * th + wobble_mm / mm_per_pt * math.sin(2 * math.pi * wobble_hz * t)
        pts.append({'t': t, 'x': cx + r * math.cos(th), 'y': cy + r * math.sin(th), 'stroke': stroke})
    template = {'cx': cx, 'cy': cy, 'a': a, 'turns': turns, 'clockwise': True}
    return pts, template
