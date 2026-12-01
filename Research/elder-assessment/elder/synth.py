# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Synthetic recordings with a known answer: a stick person (adult proportions, Winter's segment fractions)
doing chair stands, a TUG, balance stances (one-leg on either foot), a 4 m walk, resting with a tremor, the Senior
Fitness Test items (arm curl, 2 min step, chair sit-and-reach, back scratch) or a turn on the spot; then seen by a camera
(3D camera frame like InstantHMR's, or projected to 2D like YOLO's), with noise and dropped frames.

These check that the analysers see what they are meant to see. They say nothing about accuracy on real
people — that needs the validation study in MOVEWELL_SPEC.md §7.

World frame: X right (as the camera sees it), Y up, Z towards the camera (right-handed). Camera frame:
x right, y down, z forward, i.e. (X, h_cam − Y, −Z) for a level camera at height h_cam at the origin.
"""
from __future__ import annotations
import math
import random
from dataclasses import dataclass
from .series import Series, JOINTS, IDX, NAN

UP = (0.0, 1.0, 0.0)


def v_add(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def v_sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def v_mul(a, k): return (a[0] * k, a[1] * k, a[2] * k)
def v_cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])
def v_norm(a): return math.sqrt(a[0] ** 2 + a[1] ** 2 + a[2] ** 2)
def v_unit(a): return v_mul(a, 1.0 / v_norm(a))


@dataclass
class Build:
    H: float = 1.65

    @property
    def ankle_h(self): return 0.039 * self.H
    @property
    def shank(self): return 0.246 * self.H
    @property
    def thigh(self): return 0.245 * self.H
    @property
    def hip_half(self): return 0.085 * self.H
    @property
    def trunk(self): return 0.288 * self.H
    @property
    def shoulder_half(self): return 0.129 * self.H
    @property
    def upper_arm(self): return 0.186 * self.H
    @property
    def forearm(self): return 0.146 * self.H
    @property
    def hand(self): return 0.108 * self.H          # wrist to middle fingertip


def facing(yaw_deg: float):
    """Horizontal forward unit vector; yaw 0 = +X (walking to the camera's right)."""
    a = math.radians(yaw_deg)
    return (math.cos(a), 0.0, -math.sin(a))


def leg_ik(hip, ankle, f, thigh, shank):
    """Knee for a two-link leg in the plane of f and up, bending forward."""
    d = v_sub(ankle, hip)
    dist = v_norm(d)
    dist = min(dist, thigh + shank - 1e-6)
    # Angle at the hip between hip→ankle and hip→knee.
    cos_a = (thigh ** 2 + dist ** 2 - shank ** 2) / (2 * thigh * dist)
    a = math.acos(max(-1.0, min(1.0, cos_a)))
    # Direction hip → ankle in the sagittal plane (forward f, up).
    dx = d[0] * f[0] + d[2] * f[2]
    dy = d[1]
    base = math.atan2(dy, dx)
    k = base + a                       # rotate towards forward/up: knee in front of the line
    lateral = v_sub(d, v_add(v_mul(f, dx), v_mul(UP, dy)))
    return v_add(v_add(hip, v_add(v_mul(f, math.cos(k) * thigh), v_mul(UP, math.sin(k) * thigh))), v_mul(lateral, thigh / max(dist, 1e-6)))


def hand_points(b: Build, elbow, wrist, v):
    """Index fingertip and the index and little knuckles of a flat hand: along the forearm (elbow → wrist) from the
    wrist, spread along v (from the little-finger side to the index side, made perpendicular to the forearm)."""
    a = v_unit(v_sub(wrist, elbow))
    d = sum(v[k] * a[k] for k in range(3))
    w = v_unit(v_sub(v, v_mul(a, d)))
    index_base = v_add(v_add(wrist, v_mul(a, 0.48 * b.hand)), v_mul(w, 0.024))
    pinky_base = v_add(v_add(wrist, v_mul(a, 0.44 * b.hand)), v_mul(w, -0.028))
    index_tip = v_add(v_add(wrist, v_mul(a, 0.95 * b.hand)), v_mul(w, 0.02))
    return index_tip, index_base, pinky_base


def pose(b: Build, pelvis, f, ankles, lean_deg=0.0, arms='side', swing=0.0, wrist_offset=((0, 0, 0), (0, 0, 0)),
         hand_v=(None, None)):
    """All joints in the world frame. ankles: (left, right) world points (feet placed by the caller). hand_v: the
    direction from the little-finger to the index knuckle of each hand (default: thumb forward, or palms down with
    the arms held out in front)."""
    r = v_cross(f, UP)                                 # person's right
    hips = (v_sub(pelvis, v_mul(r, b.hip_half)), v_add(pelvis, v_mul(r, b.hip_half)))
    j = {}
    j['lHip'], j['rHip'] = hips
    for side, hip, ank in (('l', hips[0], ankles[0]), ('r', hips[1], ankles[1])):
        j[side + 'Knee'] = leg_ik(hip, ank, f, b.thigh, b.shank)
        j[side + 'Ankle'] = ank
        j[side + 'Heel'] = v_add(v_add(ank, v_mul(f, -0.05)), v_mul(UP, -b.ankle_h + 0.01))
        j[side + 'Toe'] = v_add(v_add(ank, v_mul(f, 0.15)), v_mul(UP, -b.ankle_h + 0.01))
    lean = math.radians(lean_deg)
    trunk_dir = v_add(v_mul(UP, math.cos(lean)), v_mul(f, math.sin(lean)))
    neck = v_add(pelvis, v_mul(trunk_dir, b.trunk))
    j['neck'] = neck
    j['nose'] = v_add(v_add(neck, v_mul(trunk_dir, 0.08 * b.H)), v_mul(f, 0.04 * b.H))
    j['lShoulder'] = v_sub(neck, v_mul(r, b.shoulder_half))
    j['rShoulder'] = v_add(neck, v_mul(r, b.shoulder_half))
    for side, sign in (('l', -1.0), ('r', 1.0)):
        sh = j[side + 'Shoulder']
        if arms == 'crossed':
            other = j[('r' if side == 'l' else 'l') + 'Shoulder']
            wrist = v_add(v_add(other, v_mul(f, 0.06)), v_mul(UP, -0.05))
            elbow = v_add(v_add(sh, v_mul(f, 0.16)), v_mul(UP, -0.20))
        elif arms == 'forward':                       # arms held out in front (postural tremor)
            elbow = v_add(sh, v_mul(f, b.upper_arm))
            wrist = v_add(elbow, v_mul(f, b.forearm))
        elif arms == 'lap':                           # resting on the thighs (rest tremor)
            elbow = v_add(v_add(sh, v_mul(UP, -b.upper_arm * 0.95)), v_mul(f, 0.05))
            wrist = v_add(v_add(elbow, v_mul(f, b.forearm * 0.9)), v_mul(UP, -0.06))
        else:                                          # hanging, swinging opposite to the same-side leg
            ang = math.radians(swing * (-sign))
            dirn = v_add(v_mul(UP, -math.cos(ang)), v_mul(f, math.sin(ang)))
            elbow = v_add(sh, v_mul(dirn, b.upper_arm))
            wrist = v_add(elbow, v_mul(v_add(dirn, v_mul(f, 0.25)), b.forearm / 1.03))
        off = wrist_offset[0 if side == 'l' else 1]
        j[side + 'Elbow'] = elbow
        j[side + 'Wrist'] = v_add(wrist, off)
        j[side + 'Finger'] = v_add(j[side + 'Wrist'], v_mul(v_unit(v_sub(wrist, elbow)), b.hand))
        v = hand_v[0 if side == 'l' else 1]
        if v is None:
            v = v_mul(r, -sign) if arms == 'forward' else f
        tip, ib, pb = hand_points(b, elbow, j[side + 'Wrist'], v)
        j[side + 'IndexTip'], j[side + 'IndexBase'], j[side + 'PinkyBase'] = tip, ib, pb
    return [j[n] for n in JOINTS]


# ---------------------------------------------------------------- movements

def smoothstep(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


def sts_state(t, start, reps, rise=1.0, up=0.4, down=1.2, rest=0.4):
    """Standing fraction s in [0, 1] and the time of each full stand (s reaches 1)."""
    cycle = rise + up + down + rest
    stands = [start + k * cycle + rise for k in range(reps)]
    if t < start:
        return 0.0, stands
    k = int((t - start) // cycle)
    if k >= reps:
        return 0.0, stands
    u = t - start - k * cycle
    if u < rise:
        return smoothstep(u / rise), stands
    if u < rise + up:
        return 1.0, stands
    if u < rise + up + down:
        return 1.0 - smoothstep((u - rise - up) / down), stands
    return 0.0, stands


def seated_to_standing(b: Build, base, f, s, lean_peak=40.0):
    """Pelvis and lean for standing fraction s, ankles fixed in front of the chair."""
    r = v_cross(f, UP)
    ankles = (v_add(v_sub(base, v_mul(r, b.hip_half)), (0, b.ankle_h, 0)),
              v_add(v_add(base, v_mul(r, b.hip_half)), (0, b.ankle_h, 0)))
    seat_y = b.ankle_h + b.shank * 0.98 + 0.01
    stand_y = b.ankle_h + (b.shank + b.thigh) * 0.995
    back = b.thigh * 0.95
    x = -back * (1 - s) ** 1.2
    y = seat_y + (stand_y - seat_y) * smoothstep(s)
    pelvis = v_add(v_add(base, v_mul(f, x)), (0, y, 0))
    lean = 8.0 * (1 - s) + lean_peak * math.sin(math.pi * min(1.0, s * 1.15))
    return pelvis, ankles, lean


def chair_stands(reps=5, H=1.65, fps=30.0, cue=1.0, reaction=0.35, rise=1.0, down=1.2, duration=None,
                 yaw=30.0, seed=1, noise=0.008, drop=0.03, mode3d=True, arms='crossed'):
    b = Build(H)
    f = facing(yaw)
    base = (0.0, 0.0, -3.2)
    start = cue + reaction
    dur = duration if duration is not None else start + reps * (rise + 0.4 + down + 0.4) + 1.5
    frames = []
    times = []
    stands = []
    n = int(dur * fps)
    for i in range(n):
        t = i / fps
        s, stands = sts_state(t, start, reps, rise=rise, down=down)
        pelvis, ankles, lean = seated_to_standing(b, base, f, s)
        frames.append(pose(b, pelvis, f, ankles, lean, arms=arms))
        times.append(t)
    answer = {'stand_times': stands, 'time_to_fifth_from_cue': stands[4] - cue if reps >= 5 else None,
              'count_in_30s': sum(1 for x in stands if cue < x <= cue + 30.0)}
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), answer


def walking_legs(b: Build, pelvis_ground, f, phase, amp_deg=24.0):
    """Ankle points for a walking phase (radians); the leading foot alternates every half stride."""
    r = v_cross(f, UP)
    L = b.thigh + b.shank
    a = math.radians(amp_deg) * math.sin(phase)
    left = v_add(v_add(v_sub(pelvis_ground, v_mul(r, b.hip_half)), v_mul(f, L * math.sin(a))), (0, b.ankle_h, 0))
    right = v_add(v_add(v_add(pelvis_ground, v_mul(r, b.hip_half)), v_mul(f, -L * math.sin(a))), (0, b.ankle_h, 0))
    lift = 0.04
    left = v_add(left, (0, max(0.0, math.cos(phase)) * lift, 0))
    right = v_add(right, (0, max(0.0, -math.cos(phase)) * lift, 0))
    return left, right


def ground_foot(b: Build, g, f, side):
    """Ankle point of a foot placed beside ground point g for facing f; side −1 left, +1 right."""
    r = v_cross(f, UP)
    return v_add(v_add(g, v_mul(r, side * b.hip_half)), (0.0, b.ankle_h, 0.0))


class Footsteps:
    """Foot placements over time: each foot stays where it was put except while it swings (a smoothstep along
    the ground with a sine lift) to its next placement."""

    def __init__(self, left, right):
        self.start = {-1: left, 1: right}
        self.at = {-1: left, 1: right}
        self.steps = []                     # (side, t_lift, t_land, from, to), in the order added

    def add(self, side, t_lift, t_land, to):
        self.steps.append((side, t_lift, t_land, self.at[side], to))
        self.at[side] = to

    def foot(self, side, t, lift=0.05):
        pos = self.start[side]
        for sd, tl, td, p0, p1 in self.steps:
            if sd != side:
                continue
            if t < tl:
                return pos
            if t < td:
                u = (t - tl) / (td - tl)
                k = smoothstep(u)
                p = v_add(v_mul(p0, 1.0 - k), v_mul(p1, k))
                return v_add(p, (0.0, lift * math.sin(math.pi * u), 0.0))
            pos = p1
        return pos


def tug(H=1.65, fps=30.0, cue=1.0, reaction=0.4, speed=0.9, cadence=100.0, seed=2, noise=0.008, drop=0.03,
        turn_s=1.6, turn_steps=4, sit_turn_steps=3, mode3d=True):
    """Stand up, walk 3 m, turn in turn_steps steps, walk back, turn in sit_turn_steps steps and sit. Feet are
    planted except while they swing; during a turn the pelvis turns while a foot swings, an equal share of the
    180° per step. Returns the series and the true times and step counts."""
    b = Build(H)
    yaw0 = 0.0
    f0, f_back = facing(yaw0), facing(yaw0 + 180.0)
    base = (-1.2, 0.0, -3.6)
    g_turn = v_add(base, v_mul(f0, 3.0))
    t_rise0 = cue + reaction
    rise = 1.2
    t_up = t_rise0 + rise
    t_turn0 = t_up + 3.0 / speed
    t_turn1 = t_turn0 + turn_s
    t_back1 = t_turn1 + 3.0 / speed
    turn2 = 1.2
    t_sit0 = t_back1 + turn2
    sit = 1.4
    t_seated = t_sit0 + sit
    dur = t_seated + 1.5
    T = 60.0 / cadence
    feet = Footsteps(ground_foot(b, base, f0, -1), ground_foot(b, base, f0, 1))
    turning = []                                  # (t_lift, t_land, heading from, heading to)
    state = {'side': 1, 'steps': 0}               # the right foot steps first

    def walk(t0, t1, g0, f):
        n = max(2, round(3.0 / (speed * T)))
        dt, sl = (t1 - t0) / n, 3.0 / n
        for k in range(1, n + 1):
            land = t0 + k * dt
            g = v_add(g0, v_mul(f, sl * k + (0.5 * sl if k < n else 0.0)))   # the last step closes up
            feet.add(state['side'], land - 0.8 * dt, land, ground_foot(b, g, f, state['side']))
            state['side'] = -state['side']
        state['steps'] += n

    def turn(t0, t1, g, h0, h1, n):
        d = (t1 - t0) / n
        sw = min(0.8 * d, 0.5)
        for k in range(1, n + 1):
            land = t0 + k * d
            ha, hb = h0 + (h1 - h0) * (k - 1) / n, h0 + (h1 - h0) * k / n
            feet.add(state['side'], land - sw, land, ground_foot(b, g, facing(hb), state['side']))
            turning.append((land - sw, land, ha, hb))
            state['side'] = -state['side']
        state['steps'] += n

    walk(t_up, t_turn0, base, f0)
    turn(t_turn0, t_turn1, g_turn, yaw0, yaw0 + 180.0, turn_steps)
    walk(t_turn1, t_back1, g_turn, f_back)
    turn(t_back1, t_sit0 - 0.3, base, yaw0 + 180.0, yaw0 + 360.0, sit_turn_steps)
    walk_steps = state['steps'] - turn_steps - sit_turn_steps
    # Close the feet up beside the chair before sitting (the other foot is still at the last-but-one heading).
    feet.add(state['side'], t_sit0 - 0.3, t_sit0, ground_foot(b, base, f0, state['side']))

    def heading(t):
        h = yaw0
        for a, c, h0, h1 in turning:
            if t < a:
                break
            if t < c:
                return h0 + (h1 - h0) * smoothstep((t - a) / (c - a))
            h = h1
        return h

    stand_y = b.ankle_h + (b.shank + b.thigh) * 0.98
    step_hz = cadence / 60.0
    times, frames = [], []
    for i in range(int(dur * fps)):
        t = i / fps
        if t < t_up:
            s = smoothstep((t - t_rise0) / rise) if t >= t_rise0 else 0.0
            pelvis, ankles, lean = seated_to_standing(b, base, f0, s)
            frames.append(pose(b, pelvis, f0, ankles, lean, arms='side'))
        elif t < t_sit0:
            if t < t_turn0:
                g = v_add(base, v_mul(f0, speed * (t - t_up)))
            elif t < t_turn1:
                g = g_turn
            elif t < t_back1:
                g = v_add(g_turn, v_mul(f_back, speed * (t - t_turn1)))
            else:
                g = base
            phase = 2 * math.pi * (step_hz / 2) * (t - t_up)
            pelvis = v_add(g, (0, stand_y + 0.01 * math.cos(2 * phase), 0))
            ankles = (feet.foot(-1, t), feet.foot(1, t))
            frames.append(pose(b, pelvis, facing(heading(t)), ankles, 3.0, arms='side', swing=15.0 * math.sin(phase)))
        else:
            s = 1.0 - smoothstep((t - t_sit0) / sit)
            pelvis, ankles, lean = seated_to_standing(b, base, f0, s, lean_peak=30.0)
            frames.append(pose(b, pelvis, f0, ankles, lean, arms='side'))
        times.append(t)
    t30 = next(t / 1000.0 for t in range(int(t_turn0 * 1000), int(t_turn1 * 1000) + 1)
               if abs(heading(t / 1000.0) - yaw0) >= 30.0)
    answer = {'seat_off_approx': t_rise0, 'stand': t_up, 'turn_start': t_turn0, 'turn_end': t_turn1,
              'heading30': t30, 'sit_start': t_sit0, 'seated_full': t_seated, 'cue': cue,
              'turn_steps': turn_steps, 'walk_steps': walk_steps}
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), answer


STANCE_FEET = {
    'side_by_side': ((-0.05, 0.0), (0.05, 0.0)),
    'semi_tandem': ((-0.03, 0.0), (0.03, 0.12)),
    'tandem': ((0.0, 0.0), (0.0, 0.25)),
    'single_leg': ((-0.06, 0.0), (0.06, 0.0)),
    'single_leg_left': ((-0.06, 0.0), (0.06, 0.0)),
    'single_leg_right': ((-0.06, 0.0), (0.06, 0.0)),
}
# The foot lifted in each one-leg stance (named by the standing leg); 'single_leg' (older records) lifts the right.
LIFTED = {'single_leg': 'r', 'single_leg_left': 'r', 'single_leg_right': 'l'}


def balance(stances=('side_by_side', 'semi_tandem', 'tandem', 'single_leg'), lose=None, H=1.65, fps=30.0,
            sway_cm=0.8, seed=3, noise=0.006, drop=0.02, gap=3.0, yaw=-90.0, mode3d=True, lift=None):
    """Stances held 10 s each (gap s between); lose = {'tandem': 6.5} ends that stance early (a step).
    lift = {'single_leg_right': 'r'} lifts that foot instead (the wrong one)."""
    lose = lose or {}
    lift = lift or {}
    b = Build(H)
    f = facing(yaw)
    r = v_cross(f, UP)
    base = (0.0, 0.0, -3.0)
    stand_y = b.ankle_h + (b.shank + b.thigh) * 0.99
    rng = random.Random(seed)
    phases = [rng.uniform(0, 6.28) for _ in range(6)]
    windows = []
    t = 1.0
    plan = []
    for st in stances:
        plan.append((st, t))
        windows.append({'stance': st, 'start': t, 'planned': 10.0})
        t += 10.0 + gap
    dur = t
    times, frames = [], []
    for i in range(int(dur * fps)):
        tt = i / fps
        current = None
        for st, t0 in plan:
            if t0 - gap * 0.5 <= tt < t0 + 10.0 + gap * 0.5:
                current = (st, t0)
        st, t0 = current if current else ('side_by_side', 0.0)
        (lx, lz), (rx, rz) = STANCE_FEET[st]
        la = v_add(v_add(v_add(base, v_mul(r, lx)), v_mul(f, lz)), (0, b.ankle_h, 0))
        ra = v_add(v_add(v_add(base, v_mul(r, rx)), v_mul(f, rz)), (0, b.ankle_h, 0))
        lifted = lift.get(st, LIFTED.get(st))
        if lifted == 'r':
            ra = v_add(v_add(ra, (0, 0.14, 0)), v_mul(f, -0.10))
        elif lifted == 'l':
            la = v_add(v_add(la, (0, 0.14, 0)), v_mul(f, -0.10))
        loss_t = lose.get(st)
        if loss_t is not None and tt >= t0 + loss_t:
            u = smoothstep((tt - t0 - loss_t) / 0.3)
            if lifted == 'r':
                ra = v_add(ra, (0, -0.14 * u, 0))
            elif lifted == 'l':
                la = v_add(la, (0, -0.14 * u, 0))
            else:
                la = v_add(la, v_mul(r, -0.25 * u))
        sway = sway_cm / 100.0
        ml = sway * (0.7 * math.sin(2 * math.pi * 0.35 * tt + phases[0]) + 0.3 * math.sin(2 * math.pi * 0.9 * tt + phases[1]))
        ap = sway * (0.7 * math.sin(2 * math.pi * 0.25 * tt + phases[2]) + 0.3 * math.sin(2 * math.pi * 0.7 * tt + phases[3]))
        mid_feet = la if lifted == 'r' else ra if lifted == 'l' else v_mul(v_add(la, ra), 0.5)
        pelvis = (mid_feet[0], stand_y, mid_feet[2])
        pelvis = v_add(v_add(pelvis, v_mul(r, ml)), v_mul(f, ap))
        frames.append(pose(b, pelvis, f, (la, ra), 2.0, arms='side'))
        times.append(tt)
    answer = {st: (lose[st] if st in lose else 10.0) for st in stances}
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), windows, answer


def walk(H=1.65, fps=30.0, cue=1.0, reaction=0.3, speed=1.0, cadence=105.0, total_m=6.0, seed=4, noise=0.008,
         drop=0.03, model_scale=1.0, arm_swing=(18.0, 18.0), mode3d=True, yaw=0.0):
    """Standing start with the toes on the 0 m line; walk total_m at `speed`; arm swing amplitudes (deg) L, R."""
    b = Build(H)
    f = facing(yaw)
    toe_line = (-2.5, 0.0, -4.5)
    start_ground = v_add(toe_line, v_mul(f, -0.15 - 0.0))   # ankle 0.15 m behind the toes
    t0 = cue + reaction
    acc = 0.8                                                # seconds to reach speed
    step_hz = cadence / 60.0
    def dist(t):
        if t < t0:
            return 0.0
        u = t - t0
        if u < acc:
            return speed * u * u / (2 * acc)
        return speed * acc / 2 + speed * (u - acc)
    t_end_walk = t0 + acc / 2 + total_m / speed
    dur = t_end_walk + 1.0
    times, frames, lead = [], [], []
    for i in range(int(dur * fps)):
        t = i / fps
        d = min(dist(t), total_m)
        g = v_add(start_ground, v_mul(f, d))
        moving = t0 <= t <= t_end_walk
        phase = 2 * math.pi * (step_hz / 2) * (t - t0) if moving else 0.0
        amp = 24.0 * min(1.0, (t - t0) / 0.5) if moving else 0.0
        ankles = walking_legs(b, g, f, phase, amp)
        stand_y = b.ankle_h + (b.shank + b.thigh) * 0.98
        pelvis = v_add(g, (0, stand_y, 0))
        sw = math.sin(phase)
        js = pose(b, pelvis, f, ankles, 3.0, arms='side', swing=0.0)
        # Arm swing per side (different amplitudes to test the left–right difference).
        r = v_cross(f, UP)
        for side, amp_a, sign in (('l', arm_swing[0], -1.0), ('r', arm_swing[1], 1.0)):
            ang = math.radians(amp_a * sw * (-sign)) if moving else 0.0
            sh = js[IDX[side + 'Shoulder']]
            dirn = v_add(v_mul(UP, -math.cos(ang)), v_mul(f, math.sin(ang)))
            elbow = v_add(sh, v_mul(dirn, b.upper_arm))
            wrist = v_add(elbow, v_mul(dirn, b.forearm))
            js[IDX[side + 'Elbow']] = elbow
            js[IDX[side + 'Wrist']] = wrist
        frames.append(js)
        times.append(t)
        heels = [js[IDX['lHeel']], js[IDX['rHeel']]]
        lead.append(max((h[0] - toe_line[0]) * f[0] + (h[2] - toe_line[2]) * f[2] for h in heels))
    t_cross = None
    for i in range(1, len(times)):
        if lead[i - 1] < 4.0 <= lead[i]:
            a, c = lead[i - 1], lead[i]
            t_cross = times[i - 1] + (4.0 - a) / (c - a) * (times[i] - times[i - 1])
            break
    answer = {'time_s': t_cross - cue if t_cross else None, 'speed': speed, 'cadence': cadence, 'cue': cue}
    series = camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d, model_scale=model_scale)
    return series, answer


def tremor(H=1.65, fps=30.0, seconds=20.0, freq_left=5.0, amp_left_mm=3.0, freq_right=None, amp_right_mm=0.0,
           posture='lap', seed=5, noise=0.0015, drop=0.01, mode3d=True):
    b = Build(H)
    f = facing(-90.0)
    base = (0.0, 0.0, -2.0)
    times, frames = [], []
    rng = random.Random(seed)
    ph = (rng.uniform(0, 6.28), rng.uniform(0, 6.28))
    for i in range(int(seconds * fps)):
        t = i / fps
        if posture == 'lap':
            pelvis, ankles, lean = seated_to_standing(b, base, f, 0.0)
        else:
            pelvis, ankles, lean = seated_to_standing(b, base, f, 1.0)
            lean = 2.0
        offs = []
        for fr, amp, p in ((freq_left, amp_left_mm, ph[0]), (freq_right, amp_right_mm, ph[1])):
            if fr:
                a = amp / 1000.0 * math.sin(2 * math.pi * fr * t + p)
                offs.append((0.0, a, a * 0.4))
            else:
                offs.append((0.0, 0.0, 0.0))
        frames.append(pose(b, pelvis, f, ankles, lean, arms=posture if posture in ('lap', 'forward') else 'side',
                           wrist_offset=(offs[0], offs[1])))
        times.append(t)
    answer = {'left': freq_left, 'right': freq_right}
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), answer


# ---------------------------------------------------------------- Senior Fitness Test items

def arm_curl(curls=17, H=1.65, fps=30.0, cue=1.0, reaction=0.3, side='right', up_s=0.7, top_s=0.1, down_s=0.7,
             rest_s=0.25, bottom_deg=170.0, top_deg=40.0, partial=(), partial_deg=110.0, upper_arm_swing_deg=0.0,
             duration=None, yaw=0.0, seed=6, noise=0.008, drop=0.03, mode3d=True):
    """Seated 30 s arm curl: the upper arm hangs beside the chair, the elbow angle (180° = straight) goes from
    bottom_deg to top_deg and back; curls whose index is in `partial` only reach partial_deg. The upper arm can
    swing forward by up to upper_arm_swing_deg as the forearm rises. Yaw 0 shows the right side to the camera."""
    b = Build(H)
    f = facing(yaw)
    base = (0.0, 0.0, -2.6)
    t0 = cue + reaction
    cycle = up_s + top_s + down_s + rest_s
    dur = duration if duration is not None else t0 + curls * cycle + 1.0

    def elbow_angle(t):
        """Angle and the share of the way up (0–1) at time t."""
        if t < t0:
            return bottom_deg, 0.0
        k = int((t - t0) // cycle)
        if k >= curls:
            return bottom_deg, 0.0
        top = partial_deg if k in partial else top_deg
        u = t - t0 - k * cycle
        if u < up_s:
            w = smoothstep(u / up_s)
        elif u < up_s + top_s:
            w = 1.0
        elif u < up_s + top_s + down_s:
            w = 1.0 - smoothstep((u - up_s - top_s) / down_s)
        else:
            w = 0.0
        return bottom_deg + (top - bottom_deg) * w, w * (bottom_deg - top) / (bottom_deg - top_deg)

    times, frames = [], []
    k = 'r' if side == 'right' else 'l'
    for i in range(int(dur * fps)):
        t = i / fps
        pelvis, ankles, lean = seated_to_standing(b, base, f, 0.0)
        js = pose(b, pelvis, f, ankles, lean, arms='lap')
        theta, w = elbow_angle(t)
        psi = math.radians(upper_arm_swing_deg * w)
        phi = math.radians(180.0 - theta)
        ua = v_add(v_mul(UP, -math.cos(psi)), v_mul(f, math.sin(psi)))       # upper arm, shoulder → elbow
        pa = v_add(v_mul(f, math.cos(psi)), v_mul(UP, math.sin(psi)))        # its forward-up normal
        fa = v_add(v_mul(ua, math.cos(phi)), v_mul(pa, math.sin(phi)))       # forearm, elbow → wrist
        sh = js[IDX[k + 'Shoulder']]
        elbow = v_add(sh, v_mul(ua, b.upper_arm))
        wrist = v_add(elbow, v_mul(fa, b.forearm))
        js[IDX[k + 'Elbow']] = elbow
        js[IDX[k + 'Wrist']] = wrist
        js[IDX[k + 'Finger']] = v_add(wrist, v_mul(fa, b.hand))
        frames.append(js)
        times.append(t)
    # The count a tester makes: full curls whose top falls in (cue, cue + 30]; one more if the arm is more than
    # halfway up (from its straight to its curled angle) on its way up at the end.
    tops = [t0 + c * cycle + up_s for c in range(curls) if c not in partial]
    count = sum(1 for x in tops if cue < x <= cue + 30.0)
    t_end = cue + 30.0
    c = int((t_end - t0) // cycle) if t_end >= t0 else -1
    u = t_end - t0 - c * cycle
    theta_end, _ = elbow_angle(t_end)
    halfway = 0 <= c < curls and c not in partial and u < up_s and theta_end <= (bottom_deg + top_deg) / 2
    answer = {'count': count + (1 if halfway else 0), 'halfway': halfway, 'cue': cue}
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), answer


def step_in_place(H=1.65, fps=30.0, cue=1.0, reaction=0.3, steps_per_min=100.0, seconds=120.0, rise=0.75,
                  low_rise=0.40, low=(), pause=None, yaw=30.0, seed=7, noise=0.008, drop=0.03, mode3d=True):
    """2 min step in place, right knee first. Each knee lifts to `rise` thigh lengths (1 − cos of the hip
    flexion, the shank hanging straight down), or to low_rise for the right-knee lifts whose index is in `low`.
    pause = (a, b): no stepping from a to b seconds after the cue (the clock keeps running)."""
    b = Build(H)
    f = facing(yaw)
    r_ = v_cross(f, UP)
    base = (0.0, 0.0, -3.2)
    P = 60.0 / steps_per_min
    t0 = cue + reaction
    dur = cue + seconds + 1.5
    plan = []                         # (side, start, peak rise)
    t = t0
    side = 1
    rights = 0
    while t + P <= dur:
        if pause is None or not (cue + pause[0] < t + P and t < cue + pause[1]):
            if side == 1:
                h = low_rise if rights in low else rise
                rights += 1
            else:
                h = rise
            plan.append((side, t, h))
            side = -side
        t += P
    L = b.thigh + b.shank
    hip_y = b.ankle_h + L * 0.995

    def flexion(sd, t):
        for s_, ts, h in plan:
            if s_ == sd and ts <= t < ts + P:
                u = (t - ts) / P
                w = smoothstep(u / 0.45) if u < 0.45 else (1.0 - smoothstep((u - 0.45) / 0.45) if u < 0.9 else 0.0)
                return math.acos(1.0 - h * w)
        return 0.0

    times, frames = [], []
    for i in range(int(dur * fps)):
        t = i / fps
        pelvis = v_add(base, (0.0, hip_y, 0.0))
        ankles = []
        for sd in (-1, 1):
            hp = v_add(pelvis, v_mul(r_, sd * b.hip_half))
            th = flexion(sd, t)
            knee = v_add(hp, v_add(v_mul(UP, -b.thigh * math.cos(th)), v_mul(f, b.thigh * math.sin(th))))
            a = v_sub(knee, v_mul(UP, b.shank))
            ankles.append((a[0], max(b.ankle_h, a[1]), a[2]))
        swing = 12.0 * (math.sin(flexion(1, t)) - math.sin(flexion(-1, t)))
        frames.append(pose(b, pelvis, f, (ankles[0], ankles[1]), 2.0, arms='side', swing=swing))
        times.append(t)
    window = [(sd, ts + 0.45 * P, h) for sd, ts, h in plan if cue < ts + 0.45 * P <= cue + seconds]
    answer = {'right_reaching': sum(1 for sd, tp, h in window if sd == 1 and h == rise),
              'left_reaching': sum(1 for sd, tp, h in window if sd == -1 and h == rise),
              'right_lifts': sum(1 for sd, tp, h in window if sd == 1), 'cue': cue}
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), answer


def sit_reach(reaches=(-0.04, 0.02), H=1.65, fps=30.0, side='right', start=1.5, reach_s=2.0, hold_s=2.5,
              back_s=1.5, rest_s=3.0, bend_trial=None, bend_extra=0.04, yaw=0.0, seed=8, noise=0.008, drop=0.03,
              mode3d=True):
    """Chair sit-and-reach. Seated on the front edge, the `side` leg straight with the heel on the floor and the
    foot at 90° to the leg, the other foot flat. Each trial slides both middle fingertips from the thigh to
    `reach` metres past (+) or short of (−) the toe tip along the leg (2 cm above its line, as a ruler laid along
    the shin reads it), holds hold_s and sits back. bend_trial: in that trial
    the extended knee then bends (the heel slides back 5 cm) while the fingertips reach bend_extra further, for
    another hold — the straight-knee reach stays the trial's true score."""
    b = Build(H)
    f = facing(yaw)
    r_ = v_cross(f, UP)
    base = (0.0, 0.0, -2.8)
    pelvis, ankles0, lean0 = seated_to_standing(b, base, f, 0.0)
    sd = 1 if side == 'right' else -1
    e = 'r' if side == 'right' else 'l'
    hip_e = v_add(pelvis, v_mul(r_, sd * b.hip_half))
    L = b.thigh + b.shank
    sin_a = (hip_e[1] - b.ankle_h) / L
    cos_a = math.sqrt(1.0 - sin_a * sin_a)
    leg = v_add(v_mul(f, cos_a), v_mul(UP, -sin_a))          # hip → ankle, straight
    foot_dir = v_add(v_mul(UP, cos_a), v_mul(f, sin_a))      # heel → toe, at 90° to the leg
    ankle_e0 = v_add(hip_e, v_mul(leg, L))
    arm = b.upper_arm + b.forearm + b.hand
    reach_len = math.sqrt(arm * arm - b.shoulder_half ** 2)  # neck → fingertips, both arms converging

    def toe_of(ankle):
        return v_add(ankle, v_mul(foot_dir, 0.14))

    rest_pt = v_add(v_add(hip_e, v_mul(leg, 0.8 * b.thigh)), v_mul(foot_dir, 0.08))
    plan = []                                                # (t0, t_reached, t_back0, t_rested, reach, bends)
    t = start
    for k, rch in enumerate(reaches):
        bends = bend_trial == k
        hold = hold_s * (2 if bends else 1) + (0.5 if bends else 0.0)
        plan.append((t, t + reach_s, t + reach_s + hold, t + reach_s + hold + back_s, rch, bends))
        t += reach_s + hold + back_s + rest_s
    dur = t

    def state(t):
        """Fingertip goal (relative to the toe: metres ahead), knee bend 0–1."""
        for t0, t1, t2, t3, rch, bends in plan:
            if t0 <= t < t3:
                if t < t1:
                    return 'reach', smoothstep((t - t0) / reach_s), rch, 0.0
                if t < t2:
                    if bends and t >= t1 + hold_s:
                        w = smoothstep((t - t1 - hold_s) / 0.5)
                        return 'reach', 1.0, rch + bend_extra * w, w
                    return 'reach', 1.0, rch, 0.0
                bend = 1.0 if bends else 0.0
                return 'reach', 1.0 - smoothstep((t - t2) / back_s), rch + (bend_extra if bends else 0.0), bend * (1.0 - smoothstep((t - t2) / back_s))
        return 'rest', 0.0, 0.0, 0.0

    times, frames = [], []
    for i in range(int(dur * fps)):
        t = i / fps
        _, w, rch, bend = state(t)
        ankle_e = v_sub(ankle_e0, v_mul(f, 0.05 * bend))
        toe = toe_of(ankle_e)
        goal = v_add(v_add(toe, v_mul(leg, rch)), v_mul(foot_dir, 0.02))
        target = v_add(v_mul(rest_pt, 1.0 - w), v_mul(goal, w))
        # Lean the trunk until the fingertips, arms straight, reach the target (bisection on the lean).
        lo, hi = 0.0, 85.0
        for _ in range(40):
            mid_l = 0.5 * (lo + hi)
            lr = math.radians(mid_l)
            neck = v_add(pelvis, v_mul(v_add(v_mul(UP, math.cos(lr)), v_mul(f, math.sin(lr))), b.trunk))
            if v_norm(v_sub(target, neck)) > reach_len:
                lo = mid_l
            else:
                hi = mid_l
        lean = hi
        anks = list(ankles0)
        anks[0 if sd == -1 else 1] = ankle_e
        js = pose(b, pelvis, f, (anks[0], anks[1]), lean, arms='lap')
        js[IDX[e + 'Toe']] = toe
        js[IDX[e + 'Heel']] = v_sub(ankle_e, v_mul(foot_dir, 0.05))
        for k2, up_off in (('l', 0.015), ('r', 0.0)):           # one hand on top of the other (stacked away from
            sh = js[IDX[k2 + 'Shoulder']]                         # the shin), fingertips even along the leg
            tip = v_add(target, v_mul(foot_dir, up_off))
            dvec = v_sub(tip, sh)
            dist = v_norm(dvec)
            u = v_mul(dvec, 1.0 / dist)
            scale = min(1.0, dist / arm)
            elbow = v_add(sh, v_mul(u, b.upper_arm * scale))
            wrist = v_add(elbow, v_mul(u, b.forearm * scale))
            js[IDX[k2 + 'Elbow']] = elbow
            js[IDX[k2 + 'Wrist']] = wrist
            js[IDX[k2 + 'Finger']] = tip
        frames.append(js)
        times.append(t)
    answer = {'trials': list(reaches), 'best': max(reaches)}
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), answer


def turn_in_place(turns=(('right', 4, 2.0), ('left', 3, 1.6)), H=1.65, fps=30.0, cue=1.0, reaction=0.5, rest=2.5,
                  yaw=-90.0, seed=9, noise=0.008, drop=0.03, mode3d=True):
    """TURN 180: standing, turn 180° on the spot, stand still; the next cue turns back. turns: (direction, steps,
    seconds) each; a turn's steps alternate feet (the foot on the turning side first) and land at equal shares of
    the 180°, the last one closing the feet up. The pelvis turns while a foot swings. Returns the series, the cue
    times and, per turn, its direction, steps and the first lift and last landing."""
    b = Build(H)
    base = (0.2, 0.0, -2.6)
    feet = Footsteps(ground_foot(b, base, facing(yaw), -1), ground_foot(b, base, facing(yaw), 1))
    turning = []                                   # (t_lift, t_land, heading from, heading to)
    cues, answer = [], []
    h = yaw
    t_cue = cue
    for direction, n, secs in turns:
        cues.append(t_cue)
        t0 = t_cue + reaction
        delta = -180.0 if direction == 'right' else 180.0      # right = clockwise from above = yaw decreasing
        side = 1 if direction == 'right' else -1
        d = secs / n
        sw = min(0.8 * d, 0.5)
        first_lift = None
        for k in range(1, n + 1):
            land = t0 + k * d
            frac = min(1.0, k / max(1, n - 1)) if n > 1 else 1.0
            ha, hb = h + delta * min(1.0, (k - 1) / max(1, n - 1)), h + delta * frac
            feet.add(side, land - sw, land, ground_foot(b, base, facing(hb), side))
            turning.append((land - sw, land, ha, hb))
            first_lift = land - sw if first_lift is None else first_lift
            side = -side
        h += delta
        last = t0 + secs
        answer.append({'direction': direction, 'steps': n, 'first_lift': first_lift, 'last_land': last})
        t_cue = last + rest
    dur = t_cue

    def heading(t):
        hh = yaw
        for a, c, h0, h1 in turning:
            if t < a:
                break
            if t < c:
                return h0 + (h1 - h0) * smoothstep((t - a) / (c - a))
            hh = h1
        return hh

    stand_y = b.ankle_h + (b.shank + b.thigh) * 0.98
    times, frames = [], []
    for i in range(int(dur * fps)):
        t = i / fps
        pelvis = v_add(base, (0, stand_y, 0))
        frames.append(pose(b, pelvis, facing(heading(t)), (feet.foot(-1, t), feet.foot(1, t)), 2.0, arms='side'))
        times.append(t)
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), cues, answer


def back_scratch(trials=(-0.06, 0.02), H=1.65, fps=30.0, over='right', start=1.5, move_s=1.5, hold_s=2.0,
                 back_s=1.2, rest_s=2.5, sideways=0.0, yaw=90.0, seed=10, noise=0.006, drop=0.03, mode3d=True):
    """Back scratch (SFT), standing: the `over` hand reaches over its shoulder and down the back, the other up the
    back from the waist; the middle fingertips meet on the spine line 10 cm behind the trunk axis, their overlap
    (+) or gap (−) along up being the trial's score (metres). Each trial moves the arms from hanging over move_s,
    holds hold_s and lowers them. sideways: the fingertips this far apart across the back (metres). yaw 90:
    the person faces away from the camera."""
    b = Build(H)
    f = facing(yaw)
    r_ = v_cross(f, UP)
    base = (0.0, 0.0, -2.8)
    stand_y = b.ankle_h + (b.shank + b.thigh) * 0.99
    pelvis = v_add(base, (0, stand_y, 0))
    feet = (ground_foot(b, base, f, -1), ground_foot(b, base, f, 1))
    rest_pose = pose(b, pelvis, f, feet, 0.0, arms='side')
    meet_y = stand_y + 0.62 * b.trunk                  # between the shoulder blades
    o, u = ('r', 'l') if over == 'right' else ('l', 'r')
    so = 1.0 if over == 'right' else -1.0              # the over hand's side (+ right)

    def spine(y, lateral):
        return v_add(v_add((pelvis[0], y, pelvis[2]), v_mul(f, -0.10)), v_mul(r_, lateral))

    top_y, low_y = stand_y + b.trunk - 0.02, stand_y + 0.05   # where the hands first reach the spine line

    def target(score, p):
        """The hands on the spine line, slid fraction p from their first contact (over hand at the shoulders,
        the other at the waist) to the trial's final position: the gap closes as they slide."""
        js = list(rest_pose)
        tip_o = spine(top_y + (meet_y - score / 2 - top_y) * p, so * sideways / 2)
        tip_u = spine(low_y + (meet_y + score / 2 - low_y) * p, -so * sideways / 2)
        sh_o, sh_u = rest_pose[IDX[o + 'Shoulder']], rest_pose[IDX[u + 'Shoulder']]
        js[IDX[o + 'Finger']] = tip_o
        js[IDX[o + 'Wrist']] = v_add(tip_o, (0, b.hand, 0))
        js[IDX[o + 'Elbow']] = v_add(v_add(v_add(sh_o, (0, 0.85 * b.upper_arm, 0)), v_mul(r_, -so * 0.04)), v_mul(f, -0.04))
        js[IDX[u + 'Finger']] = tip_u
        js[IDX[u + 'Wrist']] = v_add(tip_u, (0, -b.hand, 0))
        js[IDX[u + 'Elbow']] = v_add(v_add(v_add(sh_u, (0, -0.8 * b.upper_arm, 0)), v_mul(r_, so * 0.06)), v_mul(f, -0.12))
        return js

    plan = []
    t = start
    for sc in trials:
        plan.append((t, t + move_s, t + move_s + hold_s, t + move_s + hold_s + back_s, sc))
        t += move_s + hold_s + back_s + rest_s
    dur = t
    times, frames = [], []
    for i in range(int(dur * fps)):
        tt = i / fps
        w, sc = 0.0, 0.0
        for t0, t1, t2, t3, s_ in plan:
            if t0 <= tt < t3:
                sc = s_
                w = (tt - t0) / move_s if tt < t1 else 1.0 if tt < t2 else 1.0 - (tt - t2) / back_s
        if w <= 0.0:
            frames.append(list(rest_pose))
        elif w < 0.5:                                  # arms from hanging to the first contact on the spine
            k = smoothstep(2 * w)
            frames.append([v_add(v_mul(p, 1.0 - k), v_mul(q, k)) for p, q in zip(rest_pose, target(sc, 0.0))])
        else:                                          # sliding towards each other
            frames.append(target(sc, smoothstep(2 * w - 1)))
        times.append(tt)
    held = [p[4] for p in plan]
    tests = held[-2:]
    answer = {'trials': held, 'score': max(tests), 'over': over, 'attempts': len(held)}
    return camera(times, frames, seed=seed, noise=noise, drop=drop, mode3d=mode3d), answer


# ---------------------------------------------------------------- camera

def camera(times, frames, seed=0, noise=0.008, drop=0.03, mode3d=True, cam_h=1.0, model_scale=1.0,
           width=720, height=1280):
    """World → camera frame (+ InstantHMR-like scale error about the camera), noise, dropped frames.
    mode3d False: pinhole projection to YOLO-like normalized 2D (x × aspect, y), z = 0."""
    rng = random.Random(seed)
    rng_hand = random.Random(seed + 7919)      # the six hand points draw their own noise (older fixtures unchanged)
    focal = 1.05 * math.hypot(width, height)
    aspect = width / height
    out = []
    for fr in frames:
        if rng.random() < drop:
            out.append([(NAN, NAN, NAN)] * len(JOINTS))
            continue
        row = []
        for k, (X, Y, Z) in enumerate(fr):
            g = rng if k < 20 else rng_hand
            c = (X, cam_h - Y, -Z)
            c = (c[0] * model_scale, c[1] * model_scale, c[2] * model_scale)
            if mode3d:
                row.append((c[0] + g.gauss(0, noise), c[1] + g.gauss(0, noise), c[2] + g.gauss(0, noise)))
            else:
                u = focal * c[0] / c[2] + width / 2 + g.gauss(0, 2.0)
                v = focal * c[1] / c[2] + height / 2 + g.gauss(0, 2.0)
                row.append((u / width * aspect, v / height, 0.0))
        if not mode3d:
            for k in ('lHeel', 'rHeel', 'lToe', 'rToe', 'neck', 'lFinger', 'rFinger', 'lIndexTip', 'rIndexTip',
                      'lIndexBase', 'rIndexBase', 'lPinkyBase', 'rPinkyBase'):
                row[IDX[k]] = (NAN, NAN, NAN)       # YOLO has no feet or hand points; neck is derived later
        out.append(row)
    return Series(times=list(times), xyz=out, is3d=mode3d, metric=mode3d, source='synthetic')
