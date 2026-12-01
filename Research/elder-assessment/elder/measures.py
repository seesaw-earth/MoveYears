# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Video estimates for the standard tests (EXPERIMENTAL — not validated on real recordings).

Mirrors MoveWell/Assessment/Measures.swift. Every threshold below is an engineering prior chosen by MoveWell
(PARAMS); none is a clinical cut-off. The app shows these numbers as "video estimate (experimental)" next to
the value measured the standard way, and the public build never scores them (DisplayPolicy).

  chair_stands  – five chair stands (time to the fifth full stand) and 30 s chair stands (count)
  tug           – Timed Up and Go: total time, rise / walk out / turn / return-and-sit phases, steps
  balance       – hold time and sway for each stance window the app timed
  walk          – 4 m usual-pace walk: time for the leading heel to pass 4 m, speed, cadence, arm swing
  tremor        – dominant frequency of rhythmic wrist movement (3–12 Hz), relative to the elbow
  arm_curl      – 30 s arm curl (Senior Fitness Test): full curls of the elbow in 30 s
  step_in_place – 2 min step (Senior Fitness Test): right-knee lifts to the target height in 2 min
  sit_reach     – chair sit-and-reach (Senior Fitness Test): middle fingertips past (+) or short of (−) the toe
  turn_in_place – TURN 180: each turn on the spot, its direction, steps and time (recorded, not scored)
  back_scratch  – back scratch (Senior Fitness Test): overlap (+) or gap (−) of the middle fingertips behind the back
  The TUG also counts the steps of its turn, and the chair stands report how fast the hips rise. The dual-task
  TUG is analysed as a TUG; single-leg stances are checked against the standing leg the app asked for.

Senior Fitness Test procedures: Rikli & Jones (1999, 2013), as reproduced in the PhenX Toolkit (protocol
150202). The scoring rules mirrored here: a curl counts through the full range, back to straight in between, and
an arm more than halfway up at the end of the 30 s counts; the step test counts the right knee reaching the
target; the reach is held 2 s with the extended knee straight; the sit-and-reach and the back scratch are
practised twice and then done twice, and the better of the two test trials is kept, so when a video shows more
than two the last two are taken as the test trials.
"""
from __future__ import annotations
import math
from typing import Optional
from .series import (Series, Body, build_body, NAN, finite, sub, add, mul, dot, norm, unit, cross, mean, median,
                     percentile, std, smooth, odd_window, crossing_time, value_at, local_maxima, horizontal,
                     unwrap_deg, fill_gaps, angle_deg, knee_angle, reorient)

PARAMS = {
    'stand_ratio': 0.85,         # (hip − ankle)·up / leg length at or above which the person counts as standing
    'sit_ratio': 0.70,           # … at or below which they count as seated again
    'smooth_s': 0.20,            # moving-average window for the height ratio
    'plateau': 0.05,             # "fully standing" / "fully seated": within this share of the sit-to-stand range
    'min_coverage': 0.70,        # share of frames with a body needed to report anything
    'hands_off_chest': 0.50,     # wrist farther than this × leg length from the neck during a rise
    'turn_start_deg': 30.0,      # TUG turn: heading change since standing up
    'turn_end_deg': 150.0,
    'step_min_separation_s': 0.25,
    'step_min_prominence': 0.08,  # × leg length, ankle separation peaks
    'foot_moved': 0.12,          # × leg length: a stance foot moved this far ends a balance hold
    'foot_down': 0.03,           # × leg length: the lifted foot this close to the stance foot's height is down
    'hold_persist_s': 0.20,
    'sway_smooth_s': 0.33,
    'nose_to_heel_over_height': 0.88,   # anthropometric prior for metric scaling with the person's height
    'nose_to_ankle_over_height': 0.86,
    'ankle_ahead_of_heel_m': 0.05,
    'toe_ahead_of_ankle_m': 0.15,
    'walk_onset_m': 0.05,
    'tremor_band': (3.0, 12.0),
    'tremor_min_fps': 20.0,
    'tremor_min_seconds': 6.0,
    'tremor_segment_s': 2.0,
    'tremor_prominence': 5.0,    # peak power / median power in the band
    # 30 s arm curl: the elbow angle between upper arm and forearm (180° = straight).
    'curl_flexed_deg': 75.0,     # at or below: the forearm is fully up (the curl counts here)
    'curl_extended_deg': 135.0,  # at or above: the arm is back down, straight
    'curl_smooth_s': 0.10,
    'curl_upper_arm_deg': 25.0,  # upper arm swinging more than this within a curl (the SFT holds it still)
    # 2 min step: the knee's rise in thigh lengths, 1 + (knee − hip)·up / thigh (0 hanging, 1 thigh level).
    # Target: midway between the kneecap and the iliac crest (SFT). With the knee joint at about 0.285 of stature
    # (Winter's segment table) and the iliac crest at roughly 0.6 of stature (an approximation from adult
    # surveys), the target is about 0.16 of stature, 0.64 thigh lengths, above the standing knee joint; the
    # tester watches the front of the raised knee, about 0.1 thigh length above the joint centre at that
    # flexion. So the joint centre needs to rise about 0.55 thigh lengths. An assumption, to be validated
    # against the tape-measured target.
    'step_target_rise': 0.55,
    'step_lift_rise': 0.30,      # a knee lift starts
    'step_reset_rise': 0.15,     # the knee is down again
    'step_smooth_s': 0.10,
    'step_short_share': 0.25,    # flag when more than this share of right-knee lifts stay below the target
    # Chair sit-and-reach.
    'reach_smooth_s': 0.30,
    'reach_hold_s': 2.0,         # SFT: the reach is held 2 s
    'reach_knee_straight_deg': 160.0,
    'reach_min_separation_s': 4.0,
    'reach_min_prominence_m': 0.05,
    'reach_not_held_m': 0.03,    # a momentary reach this much beyond the held one
    'reach_hands_uneven_m': 0.05,
    # Steps of the TUG turn.
    'foot_smooth_s': 0.15,
    'foot_swing_speed': 0.40,    # leg lengths per second: the foot is moving (a movement must reach this) …
    'foot_still_speed': 0.15,    # … and lasts until the foot slows below this, i.e. has nearly landed
    'foot_min_move': 0.06,       # leg lengths: a shorter movement is not a step
    'turn_steps_from_deg': 10.0,  # the turn's steps follow the last landing within this of the walk-out heading …
    'turn_steps_to_deg': 170.0,   # … up to and including the first landing this far round
    # Turn on the spot (TURN 180).
    'turn_found_deg': 150.0,     # the heading has come this far round from where it stood: a turn
    'turn_rest_s': 1.0,          # no foot movement for this long after it: the turn is over
    'turn_ref_s': 0.5,           # the standing heading: the median over this long before the search starts
    'turn_swing_speed': 0.25,    # leg lengths per second: a turn's steps are slower than walking ones
    # Back scratch.
    'scratch_elbow_up': 0.10,    # × leg length: the over-the-shoulder elbow at least this far above its shoulder …
    'scratch_behind_m': 0.02,    # … and both middle fingertips at least this far behind the neck: in position
    'scratch_min_s': 1.0,        # an attempt: in position for at least this long (gaps up to 0.3 s bridged)
    'scratch_hold_s': 0.5,       # its score: the best median over a window this long
    'scratch_smooth_s': 0.20,
    'scratch_sideways_m': 0.05,  # fingertips farther apart than this across the back (the helper lines them up)
}


def _coverage(b: Body) -> float:
    n = sum(1 for x in b.height_ratio if x == x)
    return n / b.s.count if b.s.count else 0.0


def _events(times, h, start_index=0):
    """Hysteresis on the smoothed height ratio: ('stand', t) when it rises to stand_ratio, ('sit', t) when it
    falls to sit_ratio. Also returns the rise starts: the last upward crossing of sit_ratio before each stand."""
    hi, lo = PARAMS['stand_ratio'], PARAMS['sit_ratio']
    state = None
    events = []
    rise_start = None
    rises = []
    for i in range(start_index, len(h)):
        x = h[i]
        if not (x == x):
            continue
        if state is None:
            state = 'stand' if x >= hi else 'sit'
            continue
        prev = h[i - 1] if i > 0 else NAN
        if state == 'sit':
            if prev == prev and prev < lo <= x:
                rise_start = crossing_time(times, h, i, lo)
            if x >= hi:
                t = crossing_time(times, h, i, hi) if prev == prev else times[i]
                events.append(('stand', t))
                rises.append(rise_start if rise_start is not None else t)
                rise_start = None
                state = 'stand'
        else:
            if x <= lo:
                t = crossing_time(times, h, i, lo) if prev == prev else times[i]
                events.append(('sit', t))
                state = 'sit'
    return events, rises


def _refine(times, h, events):
    """Turn the hysteresis events into repetitions with the moments a stopwatch would use:
    seat-off (leaving the seated level), full stand (reaching the standing plateau), and, for the sit that
    follows, fully seated (back at the seated level). Levels are local: the median seated height before the
    rise and the highest point of that stand."""
    plateau = PARAMS['plateau']
    reps = []
    n = len(times)
    idx_of = lambda t: min(range(n), key=lambda i: abs(times[i] - t))
    prev_sit = times[0]
    for k, (kind, t) in enumerate(events):
        if kind != 'stand':
            if kind == 'sit':
                prev_sit = t
            continue
        nxt = next((t2 for k2, t2 in events[k + 1:] if k2 == 'sit'), None)
        seg = [i for i in range(n) if t <= times[i] <= (nxt if nxt is not None else times[-1]) and h[i] == h[i]]
        before = [h[i] for i in range(n) if prev_sit <= times[i] <= t and h[i] == h[i] and h[i] <= PARAMS['sit_ratio']]
        if not seg or not before:
            continue
        peak = max(h[i] for i in seg)
        sit_lvl = median(before)
        rng = peak - sit_lvl
        if not (rng > 0):
            continue
        full = next((times[i] for i in seg if h[i] >= peak - plateau * rng), t)
        i0 = idx_of(t)
        seat_off = None
        for i in range(i0, 0, -1):
            if h[i] == h[i] and h[i] <= sit_lvl + plateau * rng:
                seat_off = crossing_time(times, h, i + 1, sit_lvl + plateau * rng) if i + 1 < n else times[i]
                break
        seated = None
        if nxt is not None:
            after_end = next((t2 for k2, t2 in events if k2 == 'stand' and t2 > nxt), times[-1])
            after = [h[i] for i in range(n) if nxt <= times[i] <= after_end and h[i] == h[i] and h[i] <= PARAMS['sit_ratio']]
            if after:
                lvl = median(after)
                target = lvl + plateau * (peak - lvl)
                for i in range(idx_of(nxt), n):
                    if h[i] == h[i] and h[i] <= target:
                        seated = crossing_time(times, h, i, target) if i > 0 else times[i]
                        break
        reps.append({'seat_off': seat_off if seat_off is not None else t, 'stand_cross': t, 'full_stand': full,
                     'sit_cross': nxt, 'seated': seated, 'peak': peak, 'sit_level': sit_lvl})
    return reps


def _trunk_flexion(b: Body, i: int) -> float:
    if not (finite(b.neck[i]) and finite(b.hip[i])):
        return NAN
    v = sub(b.neck[i], b.hip[i])
    c = dot(unit(v), b.up)
    return math.degrees(math.acos(max(-1.0, min(1.0, c))))


def _start_index(times, cue):
    if cue is None:
        return 0
    i = 0
    while i < len(times) and times[i] < cue:
        i += 1
    return max(0, i - 1)


def chair_stands(s: Series, mode: str, cue: Optional[float] = None) -> dict:
    """mode 'five' (time to the fifth full stand) or 'thirty' (full stands in 30 s from the cue).
    Without a cue the timing starts at the first seat-off, which a stopwatch started on 'Go' does not."""
    b = build_body(s)
    out = {'measure': 'chair_' + mode, 'ok': False, 'flags': [], 'params': 'v1'}
    if _coverage(b) < PARAMS['min_coverage'] or not (b.leg_length > 0):
        out['flags'].append('low_coverage')
        return out
    h = smooth(b.height_ratio, odd_window(PARAMS['smooth_s'], b.fps))
    times = s.times
    events, _ = _events(times, h, _start_index(times, cue))
    reps = _refine(times, h, events)
    if percentile(h, 95) < PARAMS['stand_ratio']:
        out['flags'].append('never_fully_standing')
    start = cue if cue is not None else (reps[0]['seat_off'] if reps else None)
    out['start_method'] = 'cue' if cue is not None else 'seat_off'
    out['full_stands'] = [r['full_stand'] for r in reps]
    out['seat_offs'] = [r['seat_off'] for r in reps]
    # Hands leaving the chest during a rise (the arms may have been used to push up).
    for r in reps:
        hit = False
        for i, t in enumerate(times):
            if r['seat_off'] <= t <= r['full_stand'] and finite(b.neck[i]):
                d = max((norm(sub(b.j[w][i], b.neck[i])) for w in ('lWrist', 'rWrist') if finite(b.j[w][i])), default=0.0)
                if d > PARAMS['hands_off_chest'] * b.leg_length:
                    hit = True
                    break
        if hit:
            out['flags'].append('hands_off_chest')
            break
    flex = []
    for r in reps:
        vals = [v for v in (_trunk_flexion(b, i) for i, t in enumerate(times) if r['seat_off'] <= t <= r['full_stand']) if v == v]
        if vals:
            flex.append(max(vals))
    out['max_trunk_flexion_deg'] = median(flex) if flex else NAN
    out['median_rise_s'] = median([r['full_stand'] - r['seat_off'] for r in reps]) if reps else NAN
    out['rise_times_s'] = [r['full_stand'] - r['seat_off'] for r in reps]
    if s.is3d:
        # How far and how fast the hips rise from seat-off to full stand (model metres; descriptive only — the
        # muscle-power equation uses the standard test time, scoring.sts5_power / sts30_power).
        hh = smooth([dot(p, b.up) if finite(p) else NAN for p in b.hip], odd_window(PARAMS['smooth_s'], b.fps))
        heights, speeds = [], []
        for r in reps:
            d = value_at(times, hh, r['full_stand']) - value_at(times, hh, r['seat_off'])
            dt = r['full_stand'] - r['seat_off']
            if d == d and dt > 0:
                heights.append(d)
                speeds.append(d / dt)
        out['rise_height_m'] = median(heights) if heights else NAN
        out['rise_velocity_mps'] = median(speeds) if speeds else NAN
    if mode == 'five':
        out['count'] = len(reps)
        if start is not None and len(reps) >= 5:
            out['time_s'] = reps[4]['full_stand'] - start
            out['ok'] = True
        else:
            out['flags'].append('fewer_than_five')
        return out
    if start is None:
        out['flags'].append('no_start')
        return out
    end = start + 30.0
    if times[-1] < end - 0.25:
        out['flags'].append('clip_shorter_than_30s')
    stands = [t for k, t in events if k == 'stand']
    n = sum(1 for t in stands if start < t <= end)
    # STEADI: more than halfway up at the end of the 30 s counts as a stand.
    last = [k for k, t in events if t <= end]
    if last and last[-1] == 'sit' and reps:
        sit_level = median([r['sit_level'] for r in reps])
        stand_level = median([r['peak'] for r in reps])
        x_end = value_at(times, h, end)
        if x_end == x_end and x_end >= (sit_level + stand_level) / 2:
            n += 1
            out['flags'].append('last_stand_halfway')
    out['count'] = n
    out['ok'] = True
    return out


def _heading_deg(b: Body) -> list[float]:
    """Facing direction in the horizontal plane: the hip axis (left → right) turned by 90° about up."""
    out = []
    for i in range(b.s.count):
        l, r = b.j['lHip'][i], b.j['rHip'][i]
        if not (finite(l) and finite(r)):
            out.append(NAN)
            continue
        axis = sub(r, l)
        fwd = cross(b.up, axis)    # forward for a person whose right is +axis
        x, y = horizontal(b, fwd)
        out.append(math.degrees(math.atan2(y, x)) if (x * x + y * y) > 1e-12 else NAN)
    return out


def _steps(b: Body, t0: float, t1: float) -> list[float]:
    """Times of maximal horizontal ankle separation between t0 and t1 (one per step)."""
    sep = []
    for i in range(b.s.count):
        la, ra = b.j['lAnkle'][i], b.j['rAnkle'][i]
        if finite(la) and finite(ra):
            dx, dy = horizontal(b, sub(la, ra))
            sep.append(math.sqrt(dx * dx + dy * dy) / b.leg_length)
        else:
            sep.append(NAN)
    sep = smooth(sep, odd_window(0.1, b.fps))
    idx = local_maxima(sep, b.s.times, PARAMS['step_min_separation_s'], PARAMS['step_min_prominence'])
    return [b.s.times[i] for i in idx if t0 <= b.s.times[i] <= t1]


def _foot_moves(b: Body, t0: float, t1: float, swing: Optional[float] = None) -> list[tuple[float, float]]:
    """Foot movements of either foot overlapping t0–t1, as (lift, land) times sorted by landing: runs where an
    ankle's horizontal speed (positions smoothed over foot_smooth_s, central difference over ±2 frames, in leg
    lengths per second) stays at or above foot_still_speed and somewhere reaches foot_swing_speed, with at least
    foot_min_move leg lengths between the run's ends. The low threshold puts the landing close to when the foot
    is down rather than when it starts to slow. swing: another peak speed (the slower steps of a turn on the spot)."""
    times = b.s.times
    n = b.s.count
    L = b.leg_length
    win = odd_window(PARAMS['foot_smooth_s'], b.fps)
    thr = PARAMS['foot_swing_speed'] if swing is None else swing
    still, least = PARAMS['foot_still_speed'], PARAMS['foot_min_move']
    moves = []
    for name in ('lAnkle', 'rAnkle'):
        xy = [horizontal(b, p) if finite(p) else (NAN, NAN) for p in b.j[name]]
        xs = smooth([p[0] for p in xy], win)
        ys = smooth([p[1] for p in xy], win)
        speed = [NAN] * n
        for i in range(2, n - 2):
            a, c = i - 2, i + 2
            if xs[a] == xs[a] and xs[c] == xs[c] and ys[a] == ys[a] and ys[c] == ys[c] and times[c] > times[a]:
                speed[i] = math.hypot(xs[c] - xs[a], ys[c] - ys[a]) / (times[c] - times[a]) / L
        i = 0
        while i < n:
            if not (speed[i] == speed[i] and speed[i] >= still):
                i += 1
                continue
            j = i
            while j + 1 < n and speed[j + 1] == speed[j + 1] and speed[j + 1] >= still:
                j += 1
            fast = any(speed[k] >= thr for k in range(i, j + 1))
            if fast and math.hypot(xs[j] - xs[i], ys[j] - ys[i]) / L >= least and times[j] >= t0 and times[i] <= t1:
                moves.append((times[i], times[j]))
            i = j + 1
    moves.sort(key=lambda m: (m[1], m[0]))
    return moves


def tug(s: Series, cue: Optional[float] = None) -> dict:
    """Stand up, walk to the 3 m line, turn, walk back and sit (STEADI). Ends when fully seated again."""
    b = build_body(s)
    out = {'measure': 'tug', 'ok': False, 'flags': [], 'params': 'v1'}
    if _coverage(b) < PARAMS['min_coverage'] or not (b.leg_length > 0):
        out['flags'].append('low_coverage')
        return out
    times = s.times
    h = smooth(b.height_ratio, odd_window(PARAMS['smooth_s'], b.fps))
    events, _ = _events(times, h, _start_index(times, cue))
    reps = _refine(times, h, events)
    if not reps:
        out['flags'].append('never_stood')
        return out
    if len(reps) > 1:
        out['flags'].append('several_stands')
    first, last = reps[0], reps[-1]
    if last['sit_cross'] is None or last['seated'] is None:
        out['flags'].append('did_not_sit_again')
        return out
    end = last['seated']
    start = cue if cue is not None else first['seat_off']
    out['start_method'] = 'cue' if cue is not None else 'seat_off'
    out['time_s'] = end - start
    out['seat_off_s'] = first['seat_off']
    out['stand_s'] = first['full_stand']
    out['seated_s'] = end
    out['rise_s'] = first['full_stand'] - first['seat_off']
    last_standing = max((t for i, t in enumerate(times) if t < end and h[i] == h[i] and h[i] >= PARAMS['stand_ratio']),
                        default=first['full_stand'])
    out['sit_down_s'] = end - last_standing
    if s.is3d:
        heading = smooth(unwrap_deg(_heading_deg(b)), odd_window(0.3, b.fps))
        ref = value_at(times, heading, first['full_stand'])
        t_a = t_b = None
        if ref == ref:
            for i, t in enumerate(times):
                if t <= first['full_stand'] or t >= end or not (heading[i] == heading[i]):
                    continue
                d = abs(heading[i] - ref)
                if t_a is None and d >= PARAMS['turn_start_deg']:
                    t_a = t
                if t_a is not None and d >= PARAMS['turn_end_deg']:
                    t_b = t
                    break
        if t_a is not None and t_b is not None:
            out['walk_out_s'] = t_a - first['full_stand']
            out['turn_s'] = t_b - t_a
            out['return_and_sit_s'] = end - t_b
            # Arm swing on the way out and on the way back: in a side view each arm is the nearer one once, so the
            # two nearer arms give the asymmetry (3D).
            if s.metric:
                go = _arm_swing(b, first['full_stand'] + 0.3, t_a)
                back = _arm_swing(b, t_b, min(t_b + (t_a - first['full_stand']), last_standing))
                if go:
                    out['arm_swing_out_cm'] = {'left': go['left'], 'right': go['right']}
                if back:
                    out['arm_swing_back_cm'] = {'left': back['left'], 'right': back['right']}
                if go and back and go['near'] != back['near']:
                    near = {go['near']: go[go['near']], back['near']: back[back['near']]}
                    out['arm_swing_near_cm'] = near
                    out['arm_swing_asymmetry_pct'] = arm_swing_asymmetry(near['left'], near['right'])
            # Steps of the turn: the landings after the last one still facing the walk-out direction (within
            # turn_steps_from_deg) up to the first one turned at least turn_steps_to_deg. Foot movements, not
            # ankle separation: in a turn the feet stay close together. Very small shuffling steps (under about
            # 10 cm) can be missed. Descriptive — no published cut-off.
            lands = [m[1] for m in _foot_moves(b, first['full_stand'], last_standing)]
            turned = [abs(value_at(times, heading, t) - ref) for t in lands]
            pre = [k for k, t in enumerate(lands) if t <= t_a and turned[k] == turned[k]
                   and turned[k] <= PARAMS['turn_steps_from_deg']]
            post = [k for k, t in enumerate(lands) if t > t_a and turned[k] == turned[k]
                    and turned[k] >= PARAMS['turn_steps_to_deg']]
            if pre and post:
                out['turn_steps'] = post[0] - pre[-1]
                out['turn_step_times'] = lands[pre[-1] + 1:post[0] + 1]
            else:
                out['flags'].append('turn_steps_not_found')
        else:
            out['flags'].append('turn_not_found')
    steps = _steps(b, first['full_stand'], last_standing)
    out['steps'] = len(steps)
    if len(steps) >= 3:
        out['cadence_spm'] = 60.0 * (len(steps) - 1) / (steps[-1] - steps[0])
    out['ok'] = True
    return out


LIFTED_FOOT = {'single_leg_left': 'rAnkle', 'single_leg_right': 'lAnkle'}   # named by the standing leg


def balance(s: Series, windows: list[dict]) -> list[dict]:
    """windows: [{'stance': 'side_by_side'|'semi_tandem'|'tandem'|'single_leg_left'|'single_leg_right', 'start': t,
    'planned': 10}] ('single_leg', either foot, in older records). The app sets 'start' when the person is in
    position (STEADI: begin timing when steady). One-leg stances: the higher foot at the start is the lifted one;
    when it is not the one the app asked to lift, the hold is still measured (on the foot actually lifted) and
    flagged other_foot_lifted."""
    b = build_body(s)
    times = s.times
    L = b.leg_length
    results = []
    for w in windows:
        r = {'stance': w['stance'], 'start': w['start'], 'planned': w.get('planned', 10.0), 'flags': []}
        t0, t1 = w['start'], w['start'] + w.get('planned', 10.0)
        idx = [i for i, t in enumerate(times) if t0 <= t <= t1 + 1e-9]
        if not idx or not (L > 0):
            r['flags'].append('no_frames')
            results.append(r)
            continue
        ref_idx = [i for i in idx if times[i] <= t0 + 0.5]
        refs = {}
        for side in ('lAnkle', 'rAnkle'):
            pts = [b.j[side][i] for i in ref_idx if finite(b.j[side][i])]
            refs[side] = (median([p[0] for p in pts]), median([p[1] for p in pts]), median([p[2] for p in pts])) if pts else None
        lifted = None
        if w['stance'].startswith('single_leg'):
            hl = median([dot(b.j['lAnkle'][i], b.up) for i in ref_idx if finite(b.j['lAnkle'][i])])
            hr = median([dot(b.j['rAnkle'][i], b.up) for i in ref_idx if finite(b.j['rAnkle'][i])])
            if hl == hl and hr == hr:
                lifted = 'lAnkle' if hl > hr else 'rAnkle'
            if lifted is None or abs(hl - hr) / L < PARAMS['foot_down'] * 2:
                r['flags'].append('foot_not_lifted')
            else:
                r['lifted'] = 'left' if lifted == 'lAnkle' else 'right'
                asked = LIFTED_FOOT.get(w['stance'])
                if asked is not None and asked != lifted:
                    r['flags'].append('other_foot_lifted')
        persist = PARAMS['hold_persist_s']
        lost_at = None
        run_start = None
        for i in idx:
            bad = False
            for side in ('lAnkle', 'rAnkle'):
                if side == lifted or refs[side] is None or not finite(b.j[side][i]):
                    continue
                dx, dy = horizontal(b, sub(b.j[side][i], refs[side]))
                if math.sqrt(dx * dx + dy * dy) / L > PARAMS['foot_moved']:
                    bad = True
            if lifted is not None and finite(b.j['lAnkle'][i]) and finite(b.j['rAnkle'][i]):
                stance = 'rAnkle' if lifted == 'lAnkle' else 'lAnkle'
                gap = (dot(b.j[lifted][i], b.up) - dot(b.j[stance][i], b.up)) / L
                if gap < PARAMS['foot_down']:
                    bad = True
            if bad:
                if run_start is None:
                    run_start = times[i]
                if times[i] - run_start >= persist - 1e-9:
                    lost_at = run_start
                    break
            else:
                run_start = None
        hold = (lost_at - t0) if lost_at is not None else min(t1, times[idx[-1]]) - t0
        r['hold_s'] = max(0.0, hold)
        r['held_full'] = lost_at is None and times[idx[-1]] >= t1 - 0.1
        held = [i for i in idx if lost_at is None or times[i] < lost_at]
        # Sway of the hip midpoint in the horizontal plane, smoothed over a third of a second first so that
        # keypoint jitter does not read as sway. Reported as the RMS distance from its mean position.
        xs = smooth([horizontal(b, b.hip[i])[0] if finite(b.hip[i]) else NAN for i in held], odd_window(PARAMS['sway_smooth_s'], b.fps))
        ys = smooth([horizontal(b, b.hip[i])[1] if finite(b.hip[i]) else NAN for i in held], odd_window(PARAMS['sway_smooth_s'], b.fps))
        pts = [(x, y) for x, y in zip(xs, ys) if x == x and y == y]
        if len(pts) >= 5:
            mx, my = mean([p[0] for p in pts]), mean([p[1] for p in pts])
            r['sway_rms'] = math.sqrt(mean([(p[0] - mx) ** 2 + (p[1] - my) ** 2 for p in pts])) * 100.0
            r['sway_unit'] = 'cm' if s.metric else 'percent_frame_height'
        results.append(r)
    return results


def _metric_scale(b: Body, height_m: Optional[float]) -> tuple[float, str]:
    """Metres per series unit. 3D tracks are already in metres (InstantHMR's own body scale); with the person's
    height they are rescaled. 2D tracks need the height."""
    if height_m is None:
        return (1.0, 'model') if b.s.metric else (NAN, 'none')
    vals = []
    use_heels = any(finite(b.j['lHeel'][i]) for i in range(b.s.count))
    for i in range(b.s.count):
        if not (b.knee_angle[i] == b.knee_angle[i] and b.knee_angle[i] >= 150):
            continue
        nose = b.j['nose'][i]
        feet = [b.j[f][i] for f in (('lHeel', 'rHeel') if use_heels else ('lAnkle', 'rAnkle')) if finite(b.j[f][i])]
        if finite(nose) and feet:
            low = min(dot(f, b.up) for f in feet)
            vals.append(dot(nose, b.up) - low)
    if len(vals) < 5:
        return (1.0, 'model') if b.s.metric else (NAN, 'none')
    ratio = PARAMS['nose_to_heel_over_height'] if use_heels else PARAMS['nose_to_ankle_over_height']
    est = median(vals) / ratio
    return (height_m / est, 'height')


def walk(s: Series, cue: Optional[float] = None, height_m: Optional[float] = None, distance_m: float = 4.0) -> dict:
    """Usual-pace walk from a standing start. The stopwatch convention (WS/T 887 appendix C): from the start
    to when the leading heel passes the 4 m line, the toes starting at the 0 m line."""
    b = build_body(s)
    out = {'measure': 'walk', 'ok': False, 'flags': [], 'params': 'v1'}
    if _coverage(b) < PARAMS['min_coverage'] or not (b.leg_length > 0):
        out['flags'].append('low_coverage')
        return out
    k, how = _metric_scale(b, height_m)
    out['scale_method'] = how
    if not (k == k):
        out['flags'].append('needs_height_for_2d')
        return out
    times = s.times
    pel = [horizontal(b, p) if finite(p) else (NAN, NAN) for p in b.hip]
    valid = [i for i, p in enumerate(pel) if p[0] == p[0]]
    if len(valid) < 10:
        out['flags'].append('low_coverage')
        return out
    head = valid[:max(3, int(0.5 * b.fps))]
    p0 = (median([pel[i][0] for i in head]), median([pel[i][1] for i in head]))
    far = max(valid, key=lambda i: (pel[i][0] - p0[0]) ** 2 + (pel[i][1] - p0[1]) ** 2)
    d = (pel[far][0] - p0[0], pel[far][1] - p0[1])
    dn = math.hypot(*d)
    if dn * k < 1.0:
        out['flags'].append('walked_less_than_1m')
        return out
    u = (d[0] / dn, d[1] / dn)

    def along(v):
        x, y = horizontal(b, v)
        return (x * u[0] + y * u[1]) * k

    pel_d = [((pel[i][0] - p0[0]) * u[0] + (pel[i][1] - p0[1]) * u[1]) * k if pel[i][0] == pel[i][0] else NAN
             for i in range(s.count)]
    use_heels = any(finite(b.j['lHeel'][i]) for i in range(s.count))
    # Start line: the most forward toe while standing at the start.
    fronts = []
    for i in head:
        cands = []
        if use_heels:
            cands += [along(b.j[t][i]) for t in ('lToe', 'rToe') if finite(b.j[t][i])]
        if not cands:
            cands += [along(b.j[a][i]) + PARAMS['toe_ahead_of_ankle_m'] for a in ('lAnkle', 'rAnkle') if finite(b.j[a][i])]
        if cands:
            fronts.append(max(cands))
    start_line = median(fronts)
    lead = []
    for i in range(s.count):
        if use_heels:
            c = [along(b.j[hh][i]) for hh in ('lHeel', 'rHeel') if finite(b.j[hh][i])]
        else:
            c = [along(b.j[a][i]) - PARAMS['ankle_ahead_of_heel_m'] for a in ('lAnkle', 'rAnkle') if finite(b.j[a][i])]
        lead.append(max(c) - start_line if c else NAN)
    lead = smooth(lead, odd_window(0.1, b.fps))
    onset = next((times[i] for i in range(s.count) if pel_d[i] == pel_d[i] and pel_d[i] > PARAMS['walk_onset_m']), None)
    start = cue if cue is not None else onset
    out['start_method'] = 'cue' if cue is not None else 'onset'
    t_cross = None
    for i in range(1, s.count):
        if lead[i] == lead[i] and lead[i - 1] == lead[i - 1] and lead[i - 1] < distance_m <= lead[i]:
            t_cross = crossing_time(times, lead, i, distance_m)
            break
    if start is not None and t_cross is not None and t_cross > start:
        out['time_s'] = t_cross - start
        out['speed_mps'] = distance_m / out['time_s']
        out['ok'] = True
    else:
        out['flags'].append('did_not_reach_distance')
    # Steady speed: slope of the pelvis between 1 m and 0.5 m before the farthest point.
    top = max(x for x in pel_d if x == x)
    sel = [i for i in range(s.count) if pel_d[i] == pel_d[i] and 1.0 <= pel_d[i] <= top - 0.5]
    if len(sel) >= 5 and times[sel[-1]] - times[sel[0]] >= 1.0:
        tm, xm = mean([times[i] for i in sel]), mean([pel_d[i] for i in sel])
        num = sum((times[i] - tm) * (pel_d[i] - xm) for i in sel)
        den = sum((times[i] - tm) ** 2 for i in sel)
        out['steady_speed_mps'] = num / den if den > 0 else NAN
    t_walk0 = onset if onset is not None else times[0]
    steps = _steps(b, t_walk0, times[-1])
    out['steps'] = len(steps)
    if len(steps) >= 3:
        out['cadence_spm'] = 60.0 * (len(steps) - 1) / (steps[-1] - steps[0])
        iv = [b2 - a2 for a2, b2 in zip(steps, steps[1:])]
        out['step_time_cv'] = std(iv) / mean(iv) if len(iv) >= 2 else NAN
    amp = {}
    for side, wrist in (('left', 'lWrist'), ('right', 'rWrist')):
        rel = [along(sub(b.j[wrist][i], b.hip[i])) for i in range(s.count)
               if finite(b.j[wrist][i]) and finite(b.hip[i]) and pel_d[i] == pel_d[i] and pel_d[i] > 0.3]
        if len(rel) >= 10:
            amp[side] = (percentile(rel, 95) - percentile(rel, 5)) * 100.0
    if len(amp) == 2:
        out['arm_swing_cm'] = amp
        big = max(amp['left'], amp['right'])
        out['arm_swing_difference'] = abs(amp['left'] - amp['right']) / big if big > 0 else NAN
        out['arm_swing_asymmetry_pct'] = arm_swing_asymmetry(amp['left'], amp['right'])
    out['near_arm'] = _near_arm(b, p0_index=head, far_index=far)
    return out


def arm_swing_asymmetry(left: float, right: float) -> float:
    """Zifchock's symmetry angle as used for arm swing (Isaias 2012; Lewek 2010): |45° − atan(L/R)| / 90° × 100;
    0 % when both arms swing alike, 50 % when one does not swing at all."""
    if not (left == left and right == right) or (left <= 0 and right <= 0):
        return NAN
    return abs(45.0 - math.degrees(math.atan2(left, right))) / 90.0 * 100.0


def _near_arm(b: Body, p0_index: list, far_index: int) -> str:
    """The arm nearer the phone in a side view: walking towards the picture's right shows the right side (camera x
    is the picture's right in 3D and 2D alike)."""
    x0 = median([b.hip[i][0] for i in p0_index if finite(b.hip[i])])
    x1 = b.hip[far_index][0]
    return 'right' if x1 - x0 > 0 else 'left'


def _arm_swing(b: Body, t0: float, t1: float):
    """Arm swing between t0 and t1 (3D, metres): each wrist's range (5th–95th percentile) relative to the pelvis
    along the walking direction, in cm, and the arm nearer the phone. None when the pelvis moved under 1 m."""
    times = b.s.times
    sel = [i for i in range(b.s.count) if t0 <= times[i] <= t1 and finite(b.hip[i])]
    if len(sel) < 10:
        return None
    n = max(3, len(sel) // 10)
    a = [horizontal(b, b.hip[i]) for i in sel[:n]]
    c = [horizontal(b, b.hip[i]) for i in sel[len(sel) - n:]]
    d = (median([p[0] for p in c]) - median([p[0] for p in a]), median([p[1] for p in c]) - median([p[1] for p in a]))
    dn = math.hypot(d[0], d[1])
    if not (dn >= 1.0):
        return None
    u = (d[0] / dn, d[1] / dn)
    amp = {}
    for side, wrist in (('left', 'lWrist'), ('right', 'rWrist')):
        rel = []
        for i in sel:
            if finite(b.j[wrist][i]):
                x, y = horizontal(b, sub(b.j[wrist][i], b.hip[i]))
                rel.append(x * u[0] + y * u[1])
        if len(rel) >= 10:
            amp[side] = (percentile(rel, 95) - percentile(rel, 5)) * 100.0
    if len(amp) < 2:
        return None
    x0 = median([b.hip[i][0] for i in sel[:n]])
    x1 = median([b.hip[i][0] for i in sel[len(sel) - n:]])
    return {'left': amp['left'], 'right': amp['right'], 'near': 'right' if x1 - x0 > 0 else 'left'}


def _psd(x: list[float], fs: float, nper: int) -> tuple[list[float], list[float]]:
    """Welch: Hann window, 50% overlap, one-sided density (units²/Hz), mean over segments. Plain DFT."""
    hop = nper // 2
    w = [0.5 - 0.5 * math.cos(2 * math.pi * n / nper) for n in range(nper)]
    wss = sum(v * v for v in w)
    nf = nper // 2 + 1
    acc = [0.0] * nf
    segs = 0
    start = 0
    while start + nper <= len(x):
        seg = x[start:start + nper]
        m = sum(seg) / nper
        seg = [(v - m) * w[n] for n, v in enumerate(seg)]
        for k in range(nf):
            re = im = 0.0
            for n in range(nper):
                ang = 2 * math.pi * k * n / nper
                re += seg[n] * math.cos(ang)
                im -= seg[n] * math.sin(ang)
            p = (re * re + im * im) / (fs * wss)
            if 0 < k < nper / 2:
                p *= 2
            acc[k] += p
        segs += 1
        start += hop
    if segs == 0:
        return [], []
    freqs = [k * fs / nper for k in range(nf)]
    return freqs, [a / segs for a in acc]


def tremor(s: Series, start: Optional[float] = None, end: Optional[float] = None) -> dict:
    """Rhythmic movement of each hand relative to its forearm (wrist − elbow), 3–12 Hz."""
    out = {'measure': 'tremor', 'flags': [], 'params': 'v1', 'sides': {}}
    fs = s.fps()
    if not (fs == fs) or fs < PARAMS['tremor_min_fps']:
        out['flags'].append('frame_rate_too_low')
        return out
    idx = [i for i, t in enumerate(s.times) if (start is None or t >= start) and (end is None or t <= end)]
    if not idx or s.times[idx[-1]] - s.times[idx[0]] < PARAMS['tremor_min_seconds']:
        out['flags'].append('too_short')
        return out
    times = [s.times[i] for i in idx]
    nper = int(round(PARAMS['tremor_segment_s'] * fs))
    lo, hi = PARAMS['tremor_band']
    hi = min(hi, 0.45 * fs)
    for side, (wr, el) in (('left', ('lWrist', 'lElbow')), ('right', ('rWrist', 'rElbow'))):
        cols = []
        dims = 3 if s.is3d else 2
        for c in range(dims):
            v = [s.xyz[i][s_idx(wr)][c] - s.xyz[i][s_idx(el)][c] for i in idx]
            v = fill_gaps(v, times, 0.2)
            cols.append(v)
        missing = sum(1 for i in range(len(idx)) if any(not (col[i] == col[i]) for col in cols))
        if missing > 0.2 * len(idx):
            out['sides'][side] = {'flags': ['low_coverage']}
            continue
        total = None
        freqs = None
        for col in cols:
            col = [v if v == v else 0.0 for v in col]
            trend = smooth(col, odd_window(1.0, fs))
            hp = [a - b2 for a, b2 in zip(col, trend)]
            f, p = _psd(hp, fs, nper)
            freqs = f
            total = p if total is None else [a + b2 for a, b2 in zip(total, p)]
        band = [k for k, f in enumerate(freqs) if lo <= f <= hi]
        if not band:
            out['sides'][side] = {'flags': ['no_band']}
            continue
        kmax = max(band, key=lambda k: total[k])
        f0 = freqs[kmax]
        if 0 < kmax < len(total) - 1:
            a, b2, c = total[kmax - 1], total[kmax], total[kmax + 1]
            den = a - 2 * b2 + c
            if den != 0:
                f0 += 0.5 * (a - c) / den * (freqs[1] - freqs[0])
        med = median([total[k] for k in band])
        prom = total[kmax] / med if med > 0 else NAN
        df = freqs[1] - freqs[0]
        pw = sum(total[k] for k in range(len(total)) if abs(freqs[k] - freqs[kmax]) <= 1.0) * df
        unit_scale = 1000.0 if s.metric else 100.0
        out['sides'][side] = {
            'frequency_hz': f0,
            'prominence': prom,
            'rhythmic': prom == prom and prom >= PARAMS['tremor_prominence'],
            'rms': math.sqrt(pw) * unit_scale,
            'rms_unit': 'mm' if s.metric else 'percent_frame_height',
            'flags': [],
        }
    return out


# ---------------------------------------------------------------- Senior Fitness Test items

def _side_by_range(left: list[float], right: list[float]) -> str:
    """The side whose signal moves more (95th − 5th percentile); right on a tie or when neither moves."""
    rl = percentile(left, 95) - percentile(left, 5)
    rr = percentile(right, 95) - percentile(right, 5)
    return 'left' if rl == rl and (not (rr == rr) or rl > rr) else 'right'


def _coverage_of(x: list[float]) -> float:
    return sum(1 for v in x if v == v) / len(x) if x else 0.0


def arm_curl(s: Series, cue: Optional[float] = None, side: Optional[str] = None, duration: float = 30.0) -> dict:
    """30 s arm curl. A curl counts when the elbow, straight before (angle at or above curl_extended_deg), bends
    to curl_flexed_deg or less; an arm more than halfway up from its straight to its curled level when the 30 s
    end counts too. side 'left' / 'right' (the arm with the weight), or None for the arm that moves more.
    Without a cue the timing starts when the arm first leaves the straight position."""
    b = build_body(s)
    out = {'measure': 'arm_curl', 'ok': False, 'flags': [], 'params': 'v1'}
    times = s.times
    n = s.count
    win = odd_window(PARAMS['curl_smooth_s'], b.fps)
    ang = {}
    for sd in ('left', 'right'):
        k = sd[0]
        raw = []
        for i in range(n):
            sh, el, wr = b.j[k + 'Shoulder'][i], b.j[k + 'Elbow'][i], b.j[k + 'Wrist'][i]
            raw.append(angle_deg(sub(sh, el), sub(wr, el)) if finite(sh) and finite(el) and finite(wr) else NAN)
        ang[sd] = smooth(raw, win)
    if side is None:
        side = _side_by_range(ang['left'], ang['right'])
        out['side_method'] = 'range'
    else:
        out['side_method'] = 'given'
    out['side'] = side
    a = ang[side]
    if not s.is3d:
        out['flags'].append('view_dependent_2d')     # a 2D elbow angle is right only in a side view
    if _coverage_of(a) < PARAMS['min_coverage']:
        out['flags'].append('low_coverage')
        return out
    flex, ext = PARAMS['curl_flexed_deg'], PARAMS['curl_extended_deg']
    # Hysteresis: 'down' (straight, a curl may count) and 'up' (counted; must straighten first). An arm that is
    # not straight at the start has to straighten before its first curl counts.
    state0 = None
    state = None
    events = []          # (time, 'curl' | 'down')
    curls = []           # {'t', 'onset', 'min'}
    bottoms = []         # highest angle of each straight phase that a curl followed
    leave = None
    cur_max = NAN
    cur = None
    for i in range(_start_index(times, cue), n):
        x = a[i]
        if not (x == x):
            continue
        prev = a[i - 1] if i > 0 else NAN
        if state is None:
            state = state0 = 'down' if x >= ext else 'up'
            cur_max = x if state == 'down' else NAN
            continue
        if state == 'down':
            if prev == prev and prev >= ext > x:
                leave = crossing_time(times, a, i, ext)
            cur_max = x if not (cur_max == cur_max) else max(cur_max, x)
            if x <= flex:
                t = crossing_time(times, a, i, flex) if prev == prev else times[i]
                cur = {'t': t, 'onset': leave if leave is not None else t, 'min': x}
                curls.append(cur)
                bottoms.append(cur_max)
                events.append((t, 'curl'))
                state = 'up'
        else:
            if cur is not None:
                cur['min'] = min(cur['min'], x)
            if x >= ext:
                t = crossing_time(times, a, i, ext) if prev == prev else times[i]
                events.append((t, 'down'))
                state = 'down'
                cur_max = x
                leave = None
    start = cue if cue is not None else (curls[0]['onset'] if curls else None)
    out['start_method'] = 'cue' if cue is not None else 'onset'
    if start is None:
        out['flags'].append('no_start')
        return out
    end = start + duration
    if times[-1] < end - 0.25:
        out['flags'].append('clip_shorter_than_30s')
    counted = [c for c in curls if start < c['t'] <= end]
    out['curl_times'] = [c['t'] for c in counted]
    count = len(counted)
    top = median([c['min'] for c in curls]) if curls else flex
    bottom = median(bottoms) if bottoms else ext
    state_end = state0
    for t, kind in events:
        if t > end:
            break
        state_end = 'up' if kind == 'curl' else 'down'
    x_end = value_at(times, a, end)
    if state_end == 'down' and x_end == x_end and x_end <= (top + bottom) / 2:
        count += 1
        out['flags'].append('last_curl_halfway')
    out['count'] = count
    out['top_angle_deg'] = top if curls else NAN
    out['bottom_angle_deg'] = bottom if bottoms else NAN
    # The upper arm should stay still beside the body: its angle from straight down, range within each curl.
    k = side[0]
    down = mul(b.up, -1.0)
    ua = [angle_deg(sub(b.j[k + 'Elbow'][i], b.j[k + 'Shoulder'][i]), down)
          if finite(b.j[k + 'Elbow'][i]) and finite(b.j[k + 'Shoulder'][i]) else NAN for i in range(n)]
    swings = []
    for c in counted:
        nxt = next((t for t, kind in events if kind == 'down' and t > c['t']), end)
        vals = [ua[i] for i, t in enumerate(times) if c['onset'] <= t <= nxt and ua[i] == ua[i]]
        if vals:
            swings.append(max(vals) - min(vals))
    out['upper_arm_swing_deg'] = median(swings) if swings else NAN
    if swings and median(swings) > PARAMS['curl_upper_arm_deg']:
        out['flags'].append('upper_arm_moving')
    out['ok'] = True
    return out


def _standing_up(b: Body, before: Optional[float] = None):
    """Up from the frames (before `before`, if given) where each knee is straight (at least 160°): the mean
    direction ankle midpoint → hip midpoint. None with fewer than 5 such frames."""
    acc = (0.0, 0.0, 0.0)
    n = 0
    for t in range(b.s.count):
        if before is not None and b.s.times[t] >= before:
            break
        kl = knee_angle(b.j['lHip'][t], b.j['lKnee'][t], b.j['lAnkle'][t])
        kr = knee_angle(b.j['rHip'][t], b.j['rKnee'][t], b.j['rAnkle'][t])
        if kl == kl and kr == kr and kl >= 160 and kr >= 160 and finite(b.hip[t]) and finite(b.ankle[t]):
            u = unit(sub(b.hip[t], b.ankle[t]))
            if finite(u):
                acc = add(acc, u)
                n += 1
    u = unit(acc) if n >= 5 else (NAN, NAN, NAN)
    return u if finite(u) else None


def _knee_rise(b: Body, k: str) -> list[float]:
    """Knee height above where it hangs, in thigh lengths: 1 + (knee − hip)·up / thigh, the thigh the upper
    quartile of the hip–knee distance (foreshortened frames read short)."""
    hip, knee = b.j[k + 'Hip'], b.j[k + 'Knee']
    lens = [norm(sub(h, q)) for h, q in zip(hip, knee) if finite(h) and finite(q)]
    thigh = percentile(lens, 75.0) if lens else NAN
    if not (thigh > 0):
        return [NAN] * b.s.count
    return [1.0 + dot(sub(q, h), b.up) / thigh if finite(h) and finite(q) else NAN for h, q in zip(hip, knee)]


def _lifts(times: list[float], r: list[float]) -> list[dict]:
    """Knee lifts by hysteresis: one starts when the rise reaches step_lift_rise and ends when it falls back to
    step_reset_rise. Each: start, peak time and height, the time it reached the target (or None), end."""
    hi, lo, target = PARAMS['step_lift_rise'], PARAMS['step_reset_rise'], PARAMS['step_target_rise']
    lifts = []
    cur = None
    for i in range(len(r)):
        x = r[i]
        if not (x == x):
            continue
        prev = r[i - 1] if i > 0 else NAN
        if cur is None:
            if prev == prev and prev < hi <= x:
                cur = {'start': crossing_time(times, r, i, hi), 'peak_t': times[i], 'peak': x, 'target_t': None,
                       'end': None}
            else:
                continue
        if x > cur['peak']:
            cur['peak'], cur['peak_t'] = x, times[i]
        if cur['target_t'] is None and x >= target:
            cur['target_t'] = crossing_time(times, r, i, target) if prev == prev and prev < target else times[i]
        if x <= lo:
            cur['end'] = crossing_time(times, r, i, lo) if prev == prev else times[i]
            lifts.append(cur)
            cur = None
    if cur is not None:
        lifts.append(cur)
    return lifts


def step_in_place(s: Series, cue: Optional[float] = None, duration: float = 120.0) -> dict:
    """2 min step in place. The score is the number of times the right knee reaches the target height
    (step_target_rise); the left knee's count and the lifts that stayed below the target are reported too.
    Without a cue the timing starts when the first knee lift starts."""
    b = build_body(s)
    out = {'measure': 'step_in_place', 'ok': False, 'flags': [], 'params': 'v1',
           'target_rise': PARAMS['step_target_rise']}
    times = s.times
    out['up_method'] = 'body' if s.is3d else 'camera'
    if not s.is3d:
        # From the front a knee lifting towards the camera looks lower than it is (perspective): 2D needs a side view.
        out['flags'].append('view_dependent_2d')
    if not (b.leg_length > 0):
        out['flags'].append('low_coverage')
        return out
    win = odd_window(PARAMS['step_smooth_s'], b.fps)

    def find_lifts():
        r = {sd: smooth(_knee_rise(b, sd[0]), win) for sd in ('left', 'right')}
        lf = {sd: _lifts(times, r[sd]) for sd in ('left', 'right')}
        first = min((l['start'] for sd in lf for l in lf[sd] if cue is None or l['start'] >= cue), default=None)
        return r, lf, first

    rise, lifts, t_first = find_lifts()
    if s.is3d:
        # During a march one foot is nearly always lifting forward, which tilts the body's up (series.estimate_up)
        # backwards and lowers every lift. Take up from standing still before the first lift instead.
        up = _standing_up(b, before=t_first - 0.2) if t_first is not None else None
        if up is not None:
            reorient(b, up)
            out['up_method'] = 'standing'
            rise, lifts, t_first = find_lifts()
    if min(_coverage_of(rise['left']), _coverage_of(rise['right'])) < PARAMS['min_coverage']:
        out['flags'].append('low_coverage')
        return out
    start = cue if cue is not None else t_first
    out['start_method'] = 'cue' if cue is not None else 'first_lift'
    if start is None:
        out['flags'].append('no_start')
        return out
    end = start + duration
    if times[-1] < end - 0.25:
        out['flags'].append('clip_shorter_than_2min')
    peaks = []
    for sd in ('left', 'right'):
        inside = [l for l in lifts[sd] if start < l['peak_t'] <= end]
        reached = [l for l in inside if l['target_t'] is not None and start < l['target_t'] <= end]
        key = 'count' if sd == 'right' else 'left_count'
        out[key] = len(reached)
        out[sd + '_lifts'] = len(inside)
        out[sd + '_short'] = len(inside) - len(reached)
        out[sd + '_median_peak_rise'] = median([l['peak'] for l in inside]) if inside else NAN
        peaks += [l['peak_t'] for l in inside]
    covered = min(end, times[-1]) - start
    out['lifts_per_min'] = 60.0 * len(peaks) / covered if covered > 0 else NAN
    peaks.sort()
    gaps = [b2 - a2 for a2, b2 in zip(peaks, peaks[1:])]
    out['longest_pause_s'] = max(gaps) if gaps else NAN
    if out['right_lifts'] >= 4 and out['right_short'] > PARAMS['step_short_share'] * out['right_lifts']:
        out['flags'].append('right_knee_often_short')
    out['ok'] = True
    return out


def sit_reach(s: Series, side: Optional[str] = None) -> dict:
    """Chair sit-and-reach: how far the middle fingertips (the mean of the two hands) are past (+) or short of (−)
    the toe tip, in cm, measured along the extended leg (the median hip → ankle direction), as a ruler laid along
    the shin reads it. Body points only: neither gravity nor the phone's tilt enters. A trial's score is its best
    held reach: the highest median position over any reach_hold_s window in which the extended knee stays straight
    (the tester reads the reach while it is held; a median ignores a brief bounce forward and, unlike a minimum,
    is not pulled down by keypoint noise). The better of the last two trials is the result (earlier ones are the
    practice). 3D only — a 2D track has no fingertips or
    toes. Model metres: a scale error of a few per cent moves a reach of ±10 cm by under half a centimetre, below
    the test's half-inch resolution, so no height rescaling."""
    b = build_body(s)
    out = {'measure': 'sit_reach', 'ok': False, 'flags': [], 'params': 'v1', 'trials': []}
    if not s.is3d:
        out['flags'].append('needs_3d')
        return out
    times = s.times
    n = s.count
    win = odd_window(PARAMS['reach_smooth_s'], b.fps)
    knee = {}
    for sd in ('left', 'right'):
        k = sd[0]
        knee[sd] = smooth([knee_angle(b.j[k + 'Hip'][i], b.j[k + 'Knee'][i], b.j[k + 'Ankle'][i]) for i in range(n)], win)
    if side is None:
        ml, mr = median(knee['left']), median(knee['right'])
        side = 'left' if ml == ml and (not (mr == mr) or ml > mr) else 'right'
        out['side_method'] = 'knee'          # the straighter leg is the extended one
    else:
        out['side_method'] = 'given'
    out['side'] = side
    e = side[0]
    hip, ankle, toe = b.j[e + 'Hip'], b.j[e + 'Ankle'], b.j[e + 'Toe']
    dirs = [unit(sub(ankle[i], hip[i])) for i in range(n) if finite(ankle[i]) and finite(hip[i])]
    dirs = [d for d in dirs if finite(d)]
    leg = unit((median([d[0] for d in dirs]), median([d[1] for d in dirs]), median([d[2] for d in dirs]))) if dirs \
        else (NAN, NAN, NAN)
    if not finite(leg):
        out['flags'].append('low_coverage')
        return out

    def ahead(i, name):
        p = b.j[name][i]
        if not (finite(p) and finite(toe[i])):
            return NAN
        return dot(sub(p, toe[i]), leg)

    left = [ahead(i, 'lFinger') for i in range(n)]
    right = [ahead(i, 'rFinger') for i in range(n)]
    reach = [mean([l, r]) for l, r in zip(left, right)]
    if _coverage_of(reach) < PARAMS['min_coverage']:
        out['flags'].append('low_coverage')
        return out
    reach = smooth(fill_gaps(reach, times, 0.3), win)
    kn = knee[side]
    hold = PARAMS['reach_hold_s']
    held = [NAN] * n          # median reach over [t, t + hold]
    held_ok = [NAN] * n       # the same where the extended knee stays straight throughout
    for i in range(n):
        vals = []
        kmin = NAN
        j = i
        complete = False
        gap = False
        while j < n and times[j] <= times[i] + hold + 1e-9:
            if not (reach[j] == reach[j]):
                gap = True
                break
            vals.append(reach[j])
            if kn[j] == kn[j]:
                kmin = kn[j] if not (kmin == kmin) else min(kmin, kn[j])
            complete = times[j] >= times[i] + hold - 1e-9
            j += 1
        if complete and not gap and vals:
            held[i] = median(vals)
            if kmin == kmin and kmin >= PARAMS['reach_knee_straight_deg']:
                held_ok[i] = held[i]
    peaks = local_maxima(held, times, PARAMS['reach_min_separation_s'], PARAMS['reach_min_prominence_m'])
    best = None
    for q, p in enumerate(peaks):
        lo_t = (times[peaks[q - 1]] + times[p]) / 2 if q > 0 else times[0]
        hi_t = (times[p] + times[peaks[q + 1]]) / 2 if q + 1 < len(peaks) else times[-1]
        span = [i for i in range(n) if lo_t <= times[i] <= hi_t]
        trial = {'time': times[p], 'flags': []}
        score_i = None                    # the first window with the trial's best straight-knee reach
        for i in span:
            if held_ok[i] == held_ok[i] and (score_i is None or held_ok[i] > held_ok[score_i]):
                score_i = i
        trial['reach_cm'] = held_ok[score_i] * 100.0 if score_i is not None else NAN
        top_held = max(held[i] for i in span if held[i] == held[i])
        top_any = max((reach[i] for i in span if reach[i] == reach[i]), default=NAN)
        trial['peak_reach_cm'] = top_any * 100.0
        if score_i is None or top_held > held_ok[score_i] + 0.01:
            trial['flags'].append('knee_bent')
        if top_any == top_any and top_any - top_held > PARAMS['reach_not_held_m']:
            trial['flags'].append('not_held')
        if score_i is not None:
            gap = [abs(left[i] - right[i]) for i in range(n)
                   if times[score_i] <= times[i] <= times[score_i] + hold and left[i] == left[i] and right[i] == right[i]]
            if gap and median(gap) > PARAMS['reach_hands_uneven_m']:
                trial['flags'].append('hands_uneven')
        out['trials'].append(trial)
    # Two practice reaches come first (SFT): with more than two, the last two are the test trials.
    tests = out['trials'][-2:]
    if len(peaks) > 2:
        out['flags'].append('more_than_two_reaches')
    for trial in tests:
        if trial['reach_cm'] == trial['reach_cm'] and (best is None or trial['reach_cm'] > best['reach_cm']):
            best = trial
    if best is None:
        out['flags'].append('no_reach_held' if peaks else 'no_reach')
        return out
    out['reach_cm'] = best['reach_cm']
    out['along'] = 'leg'
    out['scale_method'] = 'model'
    out['ok'] = True
    return out


def turn_in_place(s: Series, cues: Optional[list[float]] = None) -> dict:
    """TURN 180: standing, turn round on the spot and stand still; the app's next cue turns back the other way.
    A turn is found where the heading comes turn_found_deg round from the standing heading (the median over
    turn_ref_s before the cue, or after the previous turn without cues). Its steps are the foot landings from the
    first after the last landing still facing the start (within turn_steps_from_deg) to the last before the feet
    rest for turn_rest_s, the closing step included, as a tester counts them. turn_s runs from that first lift to
    the last landing; from_cue_s from the cue to the last landing (the helper stops the watch when the person
    stands still, a little later). Direction: right = clockwise seen from above. 3D only: the heading needs the
    hips in depth. Recorded for the clinician; no published cut-off is applied."""
    b = build_body(s)
    out = {'measure': 'turn_in_place', 'ok': False, 'flags': [], 'params': 'v1', 'turns': []}
    if not s.is3d:
        out['flags'].append('needs_3d')
        return out
    if _coverage(b) < PARAMS['min_coverage'] or not (b.leg_length > 0):
        out['flags'].append('low_coverage')
        return out
    times = s.times
    n = s.count
    heading = smooth(unwrap_deg(_heading_deg(b)), odd_window(0.3, b.fps))
    moves = _foot_moves(b, times[0], times[-1], PARAMS['turn_swing_speed'])
    span = PARAMS['turn_ref_s']

    def heading_over(t0, t1):
        vals = [heading[i] for i in range(n) if t0 - 1e-9 <= times[i] <= t1 + 1e-9 and heading[i] == heading[i]]
        return median(vals) if vals else NAN

    if cues:
        cs = sorted(cues)
        segments = [(c, cs[q + 1] if q + 1 < len(cs) else times[-1] + 1.0, True) for q, c in enumerate(cs)]
    else:
        segments = [(times[0], times[-1] + 1.0, False)]
    while segments and len(out['turns']) < 6:
        t_from, t_until, is_cue = segments.pop(0)
        ref = heading_over(t_from - span, t_from) if is_cue else NAN
        if not (ref == ref):
            ref = heading_over(t_from, t_from + span)
        turn = {'flags': []}
        if is_cue:
            turn['cue'] = t_from
        t_found = None
        if ref == ref:
            for i in range(n):
                if t_from <= times[i] < t_until and heading[i] == heading[i] and abs(heading[i] - ref) >= PARAMS['turn_found_deg']:
                    t_found = times[i]
                    break
        if t_found is None:
            if is_cue:
                turn['flags'].append('turn_not_found')
                out['turns'].append(turn)
            continue
        turn['direction'] = 'left' if value_at(times, heading, t_found) > ref else 'right'
        seg = [m for m in moves if t_from <= m[1] < t_until]
        turned = [abs(value_at(times, heading, m[1]) - ref) for m in seg]
        pre = [k for k, m in enumerate(seg) if m[1] <= t_found and turned[k] == turned[k]
               and turned[k] <= PARAMS['turn_steps_from_deg']]
        first = pre[-1] + 1 if pre else 0
        last = None
        for k in range(first, len(seg)):
            later = [m[0] for m in seg[k + 1:]]
            rests = not later or min(later) - seg[k][1] > PARAMS['turn_rest_s']
            if seg[k][1] >= t_found and rests:
                last = k
                break
        if last is None or first > last:
            turn['flags'].append('turn_steps_not_found')
            end = t_found
        else:
            steps = seg[first:last + 1]
            end = steps[-1][1]
            turn['steps'] = len(steps)
            turn['step_times'] = [m[1] for m in steps]
            turn['start_s'] = min(m[0] for m in steps)
            turn['end_s'] = end
            turn['turn_s'] = end - turn['start_s']
            if is_cue:
                turn['from_cue_s'] = end - t_from
        final = heading_over(end, end + span)
        turn['angle_deg'] = abs(final - ref) if final == final else NAN
        out['turns'].append(turn)
        if not is_cue:
            segments.append((end + 1e-6, t_until, False))
    found = [t for t in out['turns'] if 'steps' in t]
    if not cues and len(out['turns']) > 2:
        out['flags'].append('more_than_two_turns')
    if not out['turns'] or all('direction' not in t for t in out['turns']):
        out['flags'].append('no_turn')
        return out
    out['ok'] = bool(found)
    return out


def back_scratch(s: Series, side: Optional[str] = None) -> dict:
    """Back scratch (SFT), standing: one hand over its shoulder and down the back, the other up the back from the
    waist. Score: the overlap (+) or gap (−) of the two middle fingertips along the body's up axis (estimated
    from the legs, as everywhere: no gravity), in cm; the tester lines the fingers up before measuring, so the
    sideways distance between them is not part of the score but flagged when large. side: the hand over the
    shoulder (else the arm whose elbow is higher). An attempt: in position — that elbow above its shoulder and
    both fingertips behind the neck — for scratch_min_s; its score is the best median over scratch_hold_s. The
    better of the last two attempts is the result (two practice attempts come first). 3D only, and experimental:
    behind the back the fingertips are often hidden from the camera, and the model then guesses them."""
    b = build_body(s)
    out = {'measure': 'back_scratch', 'ok': False, 'flags': [], 'params': 'v1', 'trials': []}
    if not s.is3d:
        out['flags'].append('needs_3d')
        return out
    if _coverage(b) < PARAMS['min_coverage'] or not (b.leg_length > 0):
        out['flags'].append('low_coverage')
        return out
    times = s.times
    n = s.count
    L = b.leg_length
    up = b.up

    def rise(sd, i):
        e, sh = b.j[sd + 'Elbow'][i], b.j[sd + 'Shoulder'][i]
        return dot(sub(e, sh), up) / L if finite(e) and finite(sh) else NAN

    if side is None:
        rl = [rise('l', i) for i in range(n)]
        rr = [rise('r', i) for i in range(n)]
        ml = percentile([x for x in rl if x == x], 90) if any(x == x for x in rl) else NAN
        mr = percentile([x for x in rr if x == x], 90) if any(x == x for x in rr) else NAN
        side = 'left' if ml == ml and (not (mr == mr) or ml > mr) else 'right'
        out['side_method'] = 'elbow'
    else:
        out['side_method'] = 'given'
    out['side'] = side
    o, u = side[0], ('l' if side == 'right' else 'r')

    def behind(i, name):
        p, neck, lh, rh = b.j[name][i], b.j['neck'][i], b.j['lHip'][i], b.j['rHip'][i]
        if not (finite(p) and finite(neck) and finite(lh) and finite(rh)):
            return NAN
        fwd = unit(cross(up, sub(rh, lh)))
        return -dot(sub(p, neck), fwd) if finite(fwd) else NAN

    score = [NAN] * n
    sideways = [NAN] * n
    for i in range(n):
        ro = rise(o, i)
        bo, bu = behind(i, o + 'Finger'), behind(i, u + 'Finger')
        if not (ro == ro and bo == bo and bu == bu):
            continue
        if ro >= PARAMS['scratch_elbow_up'] and bo >= PARAMS['scratch_behind_m'] and bu >= PARAMS['scratch_behind_m']:
            d = sub(b.j[u + 'Finger'][i], b.j[o + 'Finger'][i])
            score[i] = dot(d, up)
            hx, hy = horizontal(b, d)
            sideways[i] = math.hypot(hx, hy)
    win = odd_window(PARAMS['scratch_smooth_s'], b.fps)
    sm = smooth(score, win)
    # Attempts: runs in position, bridging gaps of up to 0.3 s.
    runs = []
    i = 0
    while i < n:
        if not (sm[i] == sm[i]):
            i += 1
            continue
        j = i
        k = i + 1
        while k < n:
            if sm[k] == sm[k]:
                j = k
                k += 1
            elif times[k] - times[j] <= 0.3:
                k += 1
            else:
                break
        if times[j] - times[i] >= PARAMS['scratch_min_s'] - 1e-9:
            runs.append((i, j))
        i = k
    hold = PARAMS['scratch_hold_s']
    for a, z in runs:
        best_i, best_v = None, NAN
        for i in range(a, z + 1):
            if times[i] + hold > times[z] + 1e-9:
                break
            vals = [sm[k] for k in range(i, z + 1) if times[k] <= times[i] + hold + 1e-9 and sm[k] == sm[k]]
            if vals:
                v = median(vals)
                if best_i is None or v > best_v:
                    best_i, best_v = i, v
        trial = {'time': times[a], 'flags': []}
        if best_i is None:
            trial['score_cm'] = NAN
        else:
            trial['score_cm'] = best_v * 100.0
            side_gap = [sideways[k] for k in range(best_i, z + 1)
                        if times[k] <= times[best_i] + hold + 1e-9 and sideways[k] == sideways[k]]
            if side_gap and median(side_gap) > PARAMS['scratch_sideways_m']:
                trial['flags'].append('fingers_apart_sideways')
        out['trials'].append(trial)
    if not out['trials']:
        out['flags'].append('no_attempt')
        return out
    if len(out['trials']) > 2:
        out['flags'].append('more_than_two_attempts')
    tests = [t for t in out['trials'][-2:] if t['score_cm'] == t['score_cm']]
    if not tests:
        out['flags'].append('no_attempt')
        return out
    best = max(tests, key=lambda t: t['score_cm'])
    out['score_cm'] = best['score_cm']
    out['along'] = 'up'
    out['scale_method'] = 'model'
    out['ok'] = True
    return out


def s_idx(name: str) -> int:
    from .series import IDX
    return IDX[name]
