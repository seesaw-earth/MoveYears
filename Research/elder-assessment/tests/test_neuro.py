# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""The neurological movement measures, the walk's and the TUG's arm swing, and the touchscreen tests against
synthetic recordings with a known answer (elder/synth_neuro.py)."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from elder import synth, synth_neuro as S, neuro as N, touch as T, measures as M

failures = []


def check(name, ok, got=None):
    if not ok:
        failures.append(f'{name}: {got}')


def task(r, task, side):
    return next(c for c in r['tasks'] if c['task'] == task and c.get('side') == side)


for seed in (21, 31, 41):
    # Arm drift: the right arm sinks 6 cm and turns palm-down 25°; the left holds.
    s, segs, a = S.arm_exam(seed=seed)
    r = N.arm_exam(s, segs)
    d = r['drift']
    check(f'drift drop right {seed}', abs(d['right']['drop_cm'] - 6.0) < 1.0, d['right'])
    check(f'drift drop left {seed}', abs(d['left']['drop_cm']) < 1.0, d['left'])
    check(f'drift pronation right {seed}', abs(d['right']['pronation_deg'] - 25.0) < 6.0, d['right'])
    check(f'drift pronation left {seed}', abs(d['left']['pronation_deg']) < 6.0, d['left'])
    fn = r['finger_nose']
    for side in ('left', 'right'):
        check(f'finger-nose touches {side} {seed}', fn[side]['touches'] == 5, fn[side])
        check(f'finger-nose time {side} {seed}', abs(fn[side]['time_per_touch_s'] - 2.0) < 0.15, fn[side])
        check(f'finger-nose closest {side} {seed}', fn[side]['closest_cm'] < 7.0, fn[side])
    # The left arm drifts instead, and pronates the other way round.
    s, segs, a = S.arm_exam(seed=seed, drift_side='left', drop_cm=4.0, pronation_deg=15.0)
    d = N.arm_exam(s, segs)['drift']
    check(f'drift left side {seed}', abs(d['left']['drop_cm'] - 4.0) < 1.0 and abs(d['left']['pronation_deg'] - 15.0) < 6.0, d)
    # A wobble near the nose raises the jitter.
    s0, segs0, _ = S.arm_exam(seed=seed)
    s1, segs1, _ = S.arm_exam(seed=seed, jitter_mm=(20.0, 0.0))
    j0 = N.arm_exam(s0, segs0)['finger_nose']['right']['jitter_mm']
    j1 = N.arm_exam(s1, segs1)['finger_nose']['right']['jitter_mm']
    check(f'finger-nose jitter {seed}', j1 > j0 + 3.0, (j0, j1))
    # 2D (YOLO): the wrist stands in for the fingertip; drift in shoulder widths, no turn of the palm.
    s, segs, a = S.arm_exam(seed=seed, mode3d=False)
    r = N.arm_exam(s, segs)
    check(f'drift 2d {seed}', r['drift']['right']['drop_pct'] > 8 and abs(r['drift']['left']['drop_pct']) < 3
          and 'pronation_deg' not in r['drift']['right'], r['drift'])
    check(f'finger-nose 2d {seed}', r['finger_nose']['right']['point'] == 'wrist' and r['finger_nose']['right']['touches'] == 5,
          r['finger_nose'])

    # Toe tapping and leg lifts: counts, sizes, the weaker left side, the lifts getting smaller.
    s, segs, a = S.foot_moves(seed=seed)
    r = N.foot_moves(s, segs)
    for side in ('left', 'right'):
        c = task(r, 'toe_tap', side)
        check(f'toe tap count {side} {seed}', abs(c['count'] - 25) <= 1, c)
        c = task(r, 'leg_agility', side)
        check(f'leg lift count {side} {seed}', abs(c['count'] - 15) <= 1, c)
        check(f'leg lift smaller later {side} {seed}', c['size_change_pct'] < -15, c)
    check(f'toe tap size {seed}', abs(task(r, 'toe_tap', 'right')['size'] - 4.0) < 0.8
          and abs(task(r, 'toe_tap', 'left')['size'] - 2.0) < 0.6, r['tasks'])
    s, segs, a = S.foot_moves(seed=seed, mode3d=False)
    r = N.foot_moves(s, segs)
    check(f'toe tap 2d {seed}', 'needs_3d' in task(r, 'toe_tap', 'right')['flags'], r['tasks'])
    check(f'leg lift 2d {seed}', abs(task(r, 'leg_agility', 'right')['count'] - 15) <= 1
          and task(r, 'leg_agility', 'right')['unit'] == 'pct_shin', r['tasks'])

    # Heel-to-toe walking: ten steps, two out of line or with a gap, one a step to the side.
    s, a = S.tandem_walk(seed=seed + 2)
    r = N.tandem_walk(s, cue=a['cue'], end=a['end'])
    check(f'tandem steps {seed}', r['steps'] == 10, r)
    check(f'tandem close {seed}', r['close_steps'] == a['close'], r)
    check(f'tandem side steps {seed}', r['side_steps'] == a['side_steps'], r)
    check(f'tandem gap {seed}', abs(r['gap_cm'] - 1.0) < 1.5 and r['largest_gap_cm'] > 6.0, r)
    s, a = S.tandem_walk(seed=seed + 2, mode3d=False)
    check(f'tandem 2d {seed}', 'needs_3d' in N.tandem_walk(s, cue=a['cue'], end=a['end'])['flags'])

    # Toe and heel walking: the right heel stays low on the toes.
    s, segs, a = S.heel_toe_walk(seed=seed + 3)
    r = N.heel_toe_walk(s, segs)
    tw = next(x for x in r['tasks'] if x['task'] == 'toe_walk')
    hw = next(x for x in r['tasks'] if x['task'] == 'heel_walk')
    check(f'toe walk {seed}', abs(tw['left_cm'] - 5.0) < 1.0 and abs(tw['right_cm'] - 2.0) < 1.0, tw)
    check(f'heel walk {seed}', abs(hw['left_cm'] - 6.0) < 1.0 and abs(hw['right_cm'] - 6.0) < 1.0, hw)
    check(f'toe walk steps {seed}', abs(tw['steps'] - 10) <= 1 and abs(hw['steps'] - 10) <= 1, r)
    s, segs, a = S.heel_toe_walk(seed=seed + 3, mode3d=False)
    check(f'heel toe 2d {seed}', 'needs_3d' in N.heel_toe_walk(s, segs)['flags'])

    # Hand movements from Apple Vision points.
    h, segs, a = S.hand_moves(seed=seed + 4)
    r = N.hand_moves(h, segs)
    for want, got in zip(a, r['tasks']):
        name = f"{want['task']} {want['side']} {seed}"
        check(f'hand count {name}', abs(got['count'] - want['count']) <= 1, got)
        check(f'hand rate {name}', abs(got['rate_hz'] - want['hz']) < 0.1 * want['hz'], got)
        if want['task'] == 'pron_sup':
            check(f'hand turn size {name}', abs(got['size'] - want['size']) < 0.15 * want['size'], got)
        if want['change'] <= -0.3:
            check(f'hand smaller later {name}', got['size_change_pct'] < -12, got)
        if want['change'] == 0.0:
            check(f'hand steady size {name}', abs(got['size_change_pct']) < 10, got)
    # A hand that does not move, and one out of the picture.
    h, segs, a = S.hand_moves(seed=seed + 4, tasks=(('finger_tap', 'right', 3.0, 0.02, 0.0),))
    check(f'hand still {seed}', 'no_movement' in N.hand_moves(h, segs)['tasks'][0]['flags'])
    h, segs, a = S.hand_moves(seed=seed + 4, tasks=(('finger_tap', 'right', 3.0, 1.0, 0.0),))
    for i in range(0, h.count, 3):                  # the right hand out of the picture in 2 of every 3 seconds
        if int(h.times[i]) % 3:
            for k in range(3):
                if i + k < h.count:
                    h.pts[i + k][1] = [(float('nan'), float('nan'))] * len(N.HAND)
    check(f'hand unseen {seed}', 'low_coverage' in N.hand_moves(h, segs)['tasks'][0]['flags'])

    # Arm swing: the walk (one side seen nearer) and the TUG (each arm nearer once).
    s, a = synth.walk(arm_swing=(25.0, 8.0), seed=seed)
    r = M.walk(s, cue=a['cue'], height_m=1.65)
    check(f'walk asymmetry {seed}', r['arm_swing_asymmetry_pct'] > 15 and r['near_arm'] == 'right', r)
    s, a = synth.walk(seed=seed, yaw=180.0)
    r = M.walk(s, cue=a['cue'], height_m=1.65)
    check(f'walk even, other way {seed}', r['arm_swing_asymmetry_pct'] < 3 and r['near_arm'] == 'left', r)
    s, a = synth.tug(seed=seed)
    r = M.tug(s, cue=a['cue'])
    check(f'tug arm swing {seed}', 'arm_swing_near_cm' in r and r['arm_swing_asymmetry_pct'] < 3, r)

    # Touchscreen tapping: counts, the repeated target, the slowing.
    ev, tg = S.taps(seed=seed)
    r = T.taps(ev, tg, 30.0)
    want = sum(1 for e in ev if e['down'] <= 30.0)
    check(f'taps count {seed}', r['taps'] == want and r['misses'] == want // 17, r)
    check(f'taps alternation {seed}', r['alternation_errors'] == 1, r)
    check(f'taps slowing {seed}', r['change_pct'] < -5, r)
    check(f'taps dwell {seed}', abs(r['dwell_ms'] - 90) < 10, r)
    # The spiral: the wobble's frequency and size, and none on a clean trace.
    pts, tpl = S.spiral(seed=seed)
    r = T.spiral(pts, tpl)
    check(f'spiral wobble {seed}', r['wobble_rhythmic'] and abs(r['wobble_hz'] - 5.5) < 0.3 and abs(r['wobble_mm'] - 0.42) < 0.12, r)
    check(f'spiral lifts {seed}', r['lifts'] == 1 and abs(r['turns'] - 3.0) < 0.1, r)
    pts, tpl = S.spiral(seed=seed, wobble_mm=0.0, lifts=0)
    r = T.spiral(pts, tpl)
    check(f'spiral clean {seed}', not r['wobble_rhythmic'] and r['error_mm'] < 0.05, r)
    pts, tpl = S.spiral(seed=seed, wobble_hz=8.0, wobble_mm=1.0)
    r = T.spiral(pts, tpl)
    check(f'spiral 8 Hz {seed}', abs(r['wobble_hz'] - 8.0) < 0.3, r)

# Abstentions: no segments, a spiral too short, no taps.
s, segs, a = S.arm_exam(seed=5)
check('arm exam without segments', 'no_segments' in N.arm_exam(s, [])['flags'])
check('spiral too short', 'too_short' in T.spiral([{'t': 0.0, 'x': 0.0, 'y': 0.0}], {'cx': 0, 'cy': 0, 'a': 10.0})['flags'])
check('no taps', 'no_taps' in T.taps([], [{'x': 0, 'y': 0, 'r': 10}, {'x': 100, 'y': 0, 'r': 10}], 30.0)['flags'])
check('asymmetry formula', abs(M.arm_swing_asymmetry(10.0, 0.0) - 50.0) < 1e-9 and abs(M.arm_swing_asymmetry(10.0, 10.0)) < 1e-9)

if failures:
    print('FAIL\n' + '\n'.join(failures))
    sys.exit(1)
print('PASS: neurological movement tests on synthetic recordings, 3 seeds (arm drift: sinking and turning palm-down '
      'on either side, 3D and 2D; finger-to-nose touches, time, closest approach and jitter; toe tapping and leg '
      'lifts with a weaker side and shrinking lifts; heel-to-toe steps, gaps and side steps; toe and heel walking '
      'heights; finger tapping, opening-closing and turning the hand from Apple Vision points, still and unseen '
      'hands; arm swing asymmetry in the walk and both ways of the TUG; touchscreen tapping and spiral wobble; '
      'abstentions)')
