# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Writes Tests/AssessmentKitTests/Fixtures/*.json: synthetic series (rounded to 0.1 mm) with the Python
reference's output on exactly those numbers, and the scoring cases. `swift test` checks the Swift port
against them (Tests/AssessmentKitTests/ParityTests.swift)."""
import json
import math
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from elder import synth, measures as M, scoring as sc, live as LV
from elder.series import Series

OUT = Path(__file__).resolve().parents[3] / 'Tests' / 'AssessmentKitTests' / 'Fixtures'
OUT.mkdir(parents=True, exist_ok=True)


def rounded(s: Series) -> Series:
    xyz = [[tuple(round(c, 4) if c == c else float('nan') for c in p) for p in row] for row in s.xyz]
    return Series(times=[round(t, 6) for t in s.times], xyz=xyz, is3d=s.is3d, metric=s.metric, source=s.source)


def tilted(s: Series, deg: float) -> Series:
    """The same recording seen by a camera pitched by `deg` about its x axis (no gravity is used: the measures must
    not depend on the phone being upright)."""
    c, sn = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    rot = lambda p: (p[0], p[1] * c - p[2] * sn, p[1] * sn + p[2] * c)
    xyz = [[rot(p) if all(v == v for v in p) else p for p in row] for row in s.xyz]
    return Series(times=s.times, xyz=xyz, is3d=s.is3d, metric=s.metric, source=s.source)


def encode_series(s: Series, joints: int = 20) -> dict:
    """The first `joints` keypoints of each row: the older measures read none of the six hand points, so their
    fixtures leave them out (the Swift test reads joints a row lacks as missing)."""
    return {'times': s.times, 'is3d': s.is3d, 'metric': s.metric,
            'xyz': [[None if not (c == c) else c for p in row[:joints] for c in p] for row in s.xyz]}


def clean(x):
    if isinstance(x, float):
        return None if not math.isfinite(x) else x
    if isinstance(x, dict):
        return {k: clean(v) for k, v in x.items()}
    if isinstance(x, (list, tuple)):
        return [clean(v) for v in x]
    return x


def write(name, s, call, expected, joints=20):
    data = {'series': encode_series(s, joints), 'call': call, 'expected': clean(expected)}
    (OUT / f'{name}.json').write_text(json.dumps(data, separators=(',', ':')))
    print(f'{name}: {s.count} frames')


s, _ = synth.chair_stands(reps=5, seed=1, yaw=45)
s = rounded(s)
write('chair5_3d', s, {'measure': 'chair', 'mode': 'five', 'cue': 1.0}, M.chair_stands(s, 'five', cue=1.0))
s, _ = synth.chair_stands(reps=5, seed=2, yaw=-90, mode3d=False)
s = rounded(s)
write('chair5_2d', s, {'measure': 'chair', 'mode': 'five', 'cue': 1.0}, M.chair_stands(s, 'five', cue=1.0))
s, _ = synth.chair_stands(reps=13, duration=32.5, rise=0.8, down=0.9, seed=3, fps=20.0)
s = rounded(s)
write('chair30_3d', s, {'measure': 'chair', 'mode': 'thirty', 'cue': 1.0}, M.chair_stands(s, 'thirty', cue=1.0))
s, a = synth.tug(seed=4)
s = rounded(s)
write('tug_3d', s, {'measure': 'tug', 'cue': a['cue']}, M.tug(s, cue=a['cue']))
s, wins, _ = synth.balance(lose={'tandem': 6.5, 'single_leg': 4.0}, seed=5, fps=20.0)
s = rounded(s)
write('balance_3d', s, {'measure': 'balance', 'windows': wins}, {'results': M.balance(s, wins)})
s, a = synth.walk(model_scale=1.06, seed=6, arm_swing=(22.0, 12.0))
s = rounded(s)
write('walk_3d', s, {'measure': 'walk', 'cue': a['cue'], 'height_m': 1.65}, M.walk(s, cue=a['cue'], height_m=1.65))
s, a = synth.walk(seed=7, mode3d=False, total_m=5.0)
s = rounded(s)
write('walk_2d', s, {'measure': 'walk', 'cue': a['cue'], 'height_m': 1.65}, M.walk(s, cue=a['cue'], height_m=1.65))
s, _ = synth.tremor(seed=8, seconds=12.0)
s = rounded(s)
write('tremor_3d', s, {'measure': 'tremor'}, M.tremor(s))

# A tilted camera (up comes from the body, not the phone), and a slow six-step TUG turn.
s, _ = synth.chair_stands(reps=5, seed=11, yaw=45)
s = rounded(tilted(s, 8.0))
write('chair5_tilted_3d', s, {'measure': 'chair', 'mode': 'five', 'cue': 1.0}, M.chair_stands(s, 'five', cue=1.0))
s, a = synth.tug(seed=12, turn_steps=6, turn_s=3.0)
s = rounded(s)
write('tug_turn6_3d', s, {'measure': 'tug', 'cue': a['cue']}, M.tug(s, cue=a['cue']))

# 30 s arm curl (20 fps keeps the files small): the arm found by its movement; curls stopping short and the last
# one halfway up at 30 s; 2D from the side with the arm given; no cue (timing from the first curl's onset), with
# the upper arm swinging.
def curl(name, s, cue, side=None, duration=30.0):
    s = rounded(s)
    write(name, s, {'measure': 'arm_curl', 'cue': cue, 'side': side, 'duration': duration},
          M.arm_curl(s, cue=cue, side=side, duration=duration))


s, a = synth.arm_curl(seed=13, yaw=30.0, fps=20.0)
curl('armcurl_3d', s, a['cue'])
s, a = synth.arm_curl(seed=14, partial=(3, 8), reaction=1.6, fps=20.0)
curl('armcurl_partial_halfway_3d', s, a['cue'])
s, a = synth.arm_curl(seed=15, mode3d=False, fps=20.0)
curl('armcurl_2d', s, a['cue'], side='right')
s, a = synth.arm_curl(seed=16, side='left', yaw=-30.0, upper_arm_swing_deg=40.0, fps=20.0)
curl('armcurl_left_onset_swing_3d', s, None)

# 2 min step, shortened to 30 s (the call's duration) at 20 fps: up from standing before the first lift; a tilted
# camera; 2D from the front; no cue (first lift), with a pause.
def step(name, s, cue, duration=30.0):
    s = rounded(s)
    write(name, s, {'measure': 'step', 'cue': cue, 'duration': duration}, M.step_in_place(s, cue=cue, duration=duration))


s, a = synth.step_in_place(seed=17, low=(3, 10), seconds=30.0, fps=20.0)
step('step_3d', s, a['cue'])
s, a = synth.step_in_place(seed=18, low=(5,), seconds=30.0, fps=20.0)
step('step_tilted_3d', tilted(s, -6.0), a['cue'])
s, a = synth.step_in_place(seed=19, low=(5,), yaw=-90.0, seconds=30.0, fps=20.0, mode3d=False)
step('step_2d_front', s, a['cue'])
s, a = synth.step_in_place(seed=20, pause=(10.0, 16.0), low=tuple(range(0, 30, 2)), seconds=30.0, fps=20.0)
step('step_onset_pause_3d', s, None)

# Chair sit-and-reach (20 fps), measured along the leg: two trials; a trial whose knee bends at the end; the left
# leg on a tilted camera; a 2D track (abstains).
def reach(name, s, side=None):
    s = rounded(s)
    write(name, s, {'measure': 'sit_reach', 'side': side}, M.sit_reach(s, side=side))


s, a = synth.sit_reach(seed=21, fps=20.0)
reach('sitreach_3d', s)
s, a = synth.sit_reach(reaches=(0.0, 0.05), bend_trial=1, seed=22, fps=20.0)
reach('sitreach_knee_bent_3d', s)
s, a = synth.sit_reach(reaches=(-0.12, -0.09), side='left', seed=23, fps=20.0)
reach('sitreach_left_tilted_3d', tilted(s, 7.0))
s, a = synth.sit_reach(seed=24, fps=10.0, mode3d=False)
reach('sitreach_2d', s, side='right')
s, a = synth.sit_reach(reaches=(0.06, -0.02, 0.01, 0.03), seed=25, fps=20.0)
reach('sitreach_practice_3d', s)                     # two practice reaches first: the better of the last two

# One-leg stances on each leg (20 fps): the wrong foot lifted on the right, the left one lost at 4.2 s.
s, wins, _ = synth.balance(stances=('tandem', 'single_leg_right', 'single_leg_left'), lose={'single_leg_left': 4.2},
                           lift={'single_leg_right': 'r'}, seed=26, fps=20.0)
s = rounded(s)
write('balance_oneleg_3d', s, {'measure': 'balance', 'windows': wins}, {'results': M.balance(s, wins)})


# Turn on the spot (20 fps): right then left with the app's cues; slow six steps then two, without cues, on a
# tilted camera; 2D (abstains).
def turn(name, s, cues):
    s = rounded(s)
    write(name, s, {'measure': 'turn', 'cues': cues}, M.turn_in_place(s, cues))


s, cues, _ = synth.turn_in_place(seed=27, fps=20.0)
turn('turn_3d', s, cues)
s, cues, _ = synth.turn_in_place(turns=(('left', 6, 3.6), ('right', 2, 1.2)), yaw=0.0, seed=28, fps=20.0)
turn('turn_nocue_tilted_3d', tilted(s, 6.0), None)
s, cues, _ = synth.turn_in_place(seed=29, fps=10.0, mode3d=False)
turn('turn_2d', s, cues)


# Back scratch (20 fps): right hand over, found by the elbow; left hand over (given) after two practice attempts,
# fingers apart sideways, on a tilted camera; 2D (abstains).
def scratch(name, s, side=None):
    s = rounded(s)
    write(name, s, {'measure': 'back_scratch', 'side': side}, M.back_scratch(s, side=side))


s, _ = synth.back_scratch(seed=30, fps=20.0)
scratch('scratch_3d', s)
s, _ = synth.back_scratch(over='left', trials=(-0.10, -0.08, -0.03, -0.05), sideways=0.08, seed=31, fps=20.0)
scratch('scratch_left_practice_tilted_3d', tilted(s, -7.0), side='left')
s, _ = synth.back_scratch(seed=32, fps=10.0, mode3d=False)
scratch('scratch_2d', s)

# Neurological movement tests (record-only): arm drift and finger-to-nose (3D with a wobble; 2D with the left arm
# drifting), toe tapping and leg lifts (3D; 2D at 20 fps), heel-to-toe walking, toe and heel walking; the hand
# movements from Apple Vision points; the two touchscreen tests.
from elder import synth_neuro as SN, neuro as NM, touch as TM


def seg_write(name, s, measure, segments, expected):
    write(name, s, {'measure': measure, 'segments': segments}, expected, joints=26)


s, segs, _ = SN.arm_exam(seed=41, jitter_mm=(15.0, 0.0))
s = rounded(s)
seg_write('neuro_arm_exam_3d', s, 'arm_exam', segs, NM.arm_exam(s, segs))
s, segs, _ = SN.arm_exam(seed=42, drift_side='left', drop_cm=5.0, pronation_deg=20.0, mode3d=False, fps=20.0)
s = rounded(s)
seg_write('neuro_arm_exam_left_2d', s, 'arm_exam', segs, NM.arm_exam(s, segs))
s, segs, _ = SN.foot_moves(seed=43)
s = rounded(s)
seg_write('neuro_foot_3d', s, 'foot_moves', segs, NM.foot_moves(s, segs))
s, segs, _ = SN.foot_moves(seed=44, mode3d=False, fps=20.0)
s = rounded(s)
seg_write('neuro_foot_2d', s, 'foot_moves', segs, NM.foot_moves(s, segs))
s, a = SN.tandem_walk(seed=45)
s = rounded(s)
write('neuro_tandem_3d', s, {'measure': 'tandem_walk', 'cue': a['cue'], 'end': a['end']},
      NM.tandem_walk(s, cue=a['cue'], end=a['end']), joints=26)
s, segs, _ = SN.heel_toe_walk(seed=46)
s = rounded(s)
seg_write('neuro_heel_toe_3d', s, 'heel_toe_walk', segs, NM.heel_toe_walk(s, segs))

h, segs, _ = SN.hand_moves(seed=47, tasks=(('finger_tap', 'right', 3.0, 1.0, -0.3), ('pron_sup', 'left', 1.2, 60.0, 0.0)))
h = NM.HandSeries(times=[round(t, 6) for t in h.times],
                  pts=[[[(round(x, 5), round(y, 5)) if x == x else (float('nan'), float('nan')) for x, y in hand]
                        for hand in row] for row in h.pts])
data = {'hands': {'times': h.times, 'pts': [[[None if not (c == c) else c for p in hand for c in p] for hand in row]
                                           for row in h.pts]},
        'call': {'measure': 'hand_moves', 'segments': segs}, 'expected': clean(NM.hand_moves(h, segs))}
(OUT / 'neuro_hands_vision.json').write_text(json.dumps(data, separators=(',', ':')))
print(f'neuro_hands_vision: {h.count} frames')

ev, tg = SN.taps(seed=48)
ev = [{k: round(v, 6) for k, v in e.items()} for e in ev]
data = {'touch': {'events': ev, 'targets': tg}, 'call': {'measure': 'taps', 'duration': 30.0},
        'expected': clean(TM.taps(ev, tg, 30.0))}
(OUT / 'touch_taps.json').write_text(json.dumps(data, separators=(',', ':')))
for name, kw in (('touch_spiral', {'seed': 49}), ('touch_spiral_clean', {'seed': 50, 'wobble_mm': 0.0, 'lifts': 0})):
    pts, tpl = SN.spiral(**kw)
    pts = [{'t': round(q['t'], 6), 'x': round(q['x'], 3), 'y': round(q['y'], 3), 'stroke': q['stroke']} for q in pts]
    data = {'touch': {'points': pts, 'template': tpl}, 'call': {'measure': 'spiral'}, 'expected': clean(TM.spiral(pts, tpl))}
    (OUT / f'{name}.json').write_text(json.dumps(data, separators=(',', ':')))
    print(f'{name}: {len(pts)} points')

# Live events (elder/live.py): 2D COCO frames at 15 fps as YOLO26n gives them; each fixture runs one detector the
# way the unattended mode does (live.replay).
import importlib.util as _ilu
_spec = _ilu.spec_from_file_location('test_live', Path(__file__).resolve().parents[1] / 'tests' / 'test_live.py')
TL = _ilu.module_from_spec(_spec)
_spec.loader.exec_module(TL)


def live_frames(frames):
    return [(round(t, 6), [(round(x, 5), round(y, 5)) if x == x else (float('nan'), float('nan')) for x, y in j])
            for t, j in frames]


def live_write(name, frames, call, calib=None):
    frames = live_frames(frames)
    calib = live_frames(calib) if calib is not None else None
    enc = lambda fr: [[t] + [None if not (c == c) else c for p in j for c in p] for t, j in fr]
    data = {'live': {'frames': enc(frames)}, 'call': call, 'expected': clean(LV.replay(call, frames, calib))}
    if calib is not None:
        data['live']['calib'] = enc(calib)
    (OUT / f'{name}.json').write_text(json.dumps(data, separators=(',', ':')))
    print(f'{name}: {len(frames)} frames')


s, _ = synth.chair_stands(reps=5, yaw=-90, seed=51, cue=2.5)
live_write('live_stands_front', LV.project(s, seed=51, **TL.PORTRAIT),
           {'detector': 'stands', 'posture': 'seated', 'ready_until': 2.5, 'start': 2.5, 'target': 5})
s, _ = synth.chair_stands(reps=5, yaw=-45, seed=52, cue=2.5, arms='side')
live_write('live_stands_arms', LV.project(s, seed=52, **TL.PORTRAIT),
           {'detector': 'stands', 'posture': 'seated', 'ready_until': 2.5, 'start': 2.5, 'target': 5})
s, _ = synth.chair_stands(reps=14, yaw=0, seed=53, cue=2.5, duration=34.0)
live_write('live_stands_30s', LV.project(s, seed=53, **TL.PORTRAIT),
           {'detector': 'stands', 'posture': 'seated', 'ready_until': 2.5, 'start': 2.5, 'end': 33.7})
s, _ = synth.tug(seed=54, cue=2.5)
live_write('live_tug', LV.project(s, seed=54, **TL.LANDSCAPE),
           {'detector': 'tug', 'posture': 'seated', 'ready_until': 2.5, 'start': 2.5})
s, _ = synth.walk(seed=55, cue=2.5, speed=0.8)
live_write('live_walk', LV.project(s, seed=55, **TL.LANDSCAPE),
           {'detector': 'walk', 'posture': 'standing', 'ready_until': 2.5, 'start': 2.5},
           calib=LV.project(TL.standing_at(1.5, -4.5, 0.0, 55), seed=155, **TL.LANDSCAPE))
s, wins, _ = synth.balance(stances=('side_by_side', 'semi_tandem', 'tandem'), lose={'tandem': 6.5}, seed=56)
live_write('live_balance', LV.project(s, seed=56, **TL.PORTRAIT),
           {'detector': 'stance', 'posture': 'standing', 'windows': [w['start'] for w in wins], 'length': 10.0})
s, _ = synth.step_in_place(seed=57, yaw=-90, cue=2.5, low=(3, 7), seconds=40)
live_write('live_knees', LV.project(s, seed=57, **TL.PORTRAIT),
           {'detector': 'knees', 'posture': 'standing', 'ready_until': 2.5, 'start': 2.5, 'end': 42.5})
s, _ = synth.arm_curl(seed=58, yaw=-45, cue=2.5, partial=(4,))
live_write('live_curls', LV.project(s, seed=58, **TL.PORTRAIT),
           {'detector': 'curls', 'posture': 'seated', 'ready_until': 2.5, 'start': 2.5, 'end': 32.5})
live_write('live_fall', LV.project(TL.fall_series(direction_yaw=90, seed=59), seed=59, **TL.PORTRAIT),
           {'detector': 'fall', 'posture': 'standing', 'ready_until': 3.0, 'start': 2.0})
live_write('live_fall_gone', LV.project(TL.fall_series(direction_yaw=0, seed=60, gone_after=0.5), seed=60, **TL.PORTRAIT),
           {'detector': 'fall', 'posture': 'standing', 'ready_until': 3.0, 'start': 2.0})
s, _ = synth.sit_reach(seed=61, yaw=-90)
live_write('live_no_fall', LV.project(s, seed=61, **TL.PORTRAIT), {'detector': 'fall', 'posture': 'seated'})

# Scoring cases: each a function name, keyword arguments and the expected result.
cases = []


def case(fn, **kw):
    f = getattr(sc, fn)
    cases.append({'fn': fn, 'args': kw, 'expected': clean(f(**kw))})


for t in (None, 3.0, 4.81, 4.82, 6.20, 6.21, 8.70, 8.71, 30.0):
    case('sppb_gait_points', time_4m_s=t)
for t in (None, 9.0, 11.19, 11.20, 13.69, 13.70, 16.69, 16.70, 60.0, 60.01):
    case('sppb_chair_points', time_5_s=t)
for a in ((None, None, None), (9.9, 10, 10), (10, 7, None), (10, 10, 2.9), (10, 10, 3.0), (10, 10, 10.0)):
    case('sppb_balance_points', side_by_side_s=a[0], semi_tandem_s=a[1], tandem_s=a[2])
case('sppb', side_by_side_s=10, semi_tandem_s=10, tandem_s=5, gait_4m_s=6.0, chair5_s=12.0)
case('sppb', side_by_side_s=10, semi_tandem_s=10, tandem_s=2, gait_4m_s=7.0, chair5_s=15.0)
case('frail', fatigue=True, resistance=True, ambulation=False, illnesses=5, weight_loss=False)
case('frail', fatigue=False, resistance=False, ambulation=False, illnesses=1, weight_loss=False)
case('sarcf', strength=1, walking=1, chair=1, stairs=1, falls=0)
case('sarcf', strength=0, walking=1, chair=0, stairs=0, falls=0, calf_cm=32.5, sex='female')
no = {'fell': False, 'unsteady': False, 'worried': False}
key = {'fell': True, 'unsteady': False, 'worried': True}
sev = dict(key, injury=False, two_or_more=False, could_not_get_up=False, syncope=False)
case('fall_risk', answers=no)
case('fall_risk', answers={'fell': True})
case('fall_risk', answers=sev)
case('fall_risk', answers=dict(sev, injury=True), frail_points=0)
case('fall_risk', answers=sev, frail_points=3)
case('fall_risk', answers=sev, frail_points=2)
case('fall_risk', answers=sev, frail_points=2, gait_speed_mps=0.79)
case('fall_risk', answers=sev, frail_points=2, gait_speed_mps=0.80)
case('fall_risk', answers=sev, frail_points=0, tug_s=15.1)
case('sarcopenia', framework='AWGS', sex='male', sarcf_points=4, chair5_s=12.0)
case('sarcopenia', framework='AWGS', sex='female', sarcf_points=1, calf_cm=32.0, grip_kg=20.0, chair5_s=10.0)
case('sarcopenia', framework='AWGS', sex='male', sarcf_points=5, grip_kg=27.9, gait_speed_mps=0.95, sppb_points=9)
case('sarcopenia', framework='EWGSOP2', sex='female', sarcf_points=6, grip_kg=15.9, tug_s=20.0, gait_speed_mps=0.8)
case('sarcopenia', framework='EWGSOP2', sex='male', sarcf_points=4, chair5_s=15.0)
case('sarcopenia', framework='AWGS2025', sex='male', grip_kg=33.9, age=60.0)
case('sarcopenia', framework='AWGS2025', sex='male', grip_kg=33.0, age=65.0)
case('sarcopenia', framework='AWGS2025', sex='male', sarcf_points=5, chair5_s=14.0, gait_speed_mps=0.9, sppb_points=8, age=72.0)
case('sarcopenia', framework='AWGS2025', sex='female', finger_ring='smaller', grip_kg=19.0, chair5_s=10.5,
     gait_speed_mps=1.1, sppb_points=9, age=58.0)
case('sarcopenia', framework='AWGS2025', sex='female', sarcf_points=1, calf_cm=32.0, age=80.0)
case('sarcopenia', framework='AWGS2025', sex='male', grip_kg=20.0, age=45.0)
case('sarcopenia', framework='AWGS2025', sex='male', grip_kg=20.0)
case('icope_locomotion', chair5_s=14.01)
case('chair30_below_average', age=72, sex='male', count=11)
case('change', measure='gait_speed_mps', before=1.00, after=0.90)
case('change', measure='tug_s', before=11.5, after=9.2)
case('change', measure='chair30_count', before=10, after=12)
case('change', measure='sts30_rel_power_wkg', before=2.00, after=2.33, sex='female')
case('change', measure='sts30_rel_power_wkg', before=3.00, after=2.59, sex='male')
case('change', measure='sts30_rel_power_wkg', before=2.0, after=2.5)
case('change', measure='arm_curl_count', before=10, after=15)
# Senior Fitness Test norms (boundaries, percentile positions, ages outside the tables).
for measure, set_name, age, sex, value in [
        ('arm_curl_count', 'SFT_US', 72, 'female', 11), ('arm_curl_count', 'SFT_US', 72, 'female', 12),
        ('arm_curl_count', 'SFT_US', 72, 'female', 18), ('arm_curl_count', 'SFT_US', 95, 'male', 12),
        ('arm_curl_count', 'SFT_US', 70, None, 12), ('arm_curl_count', 'CN_URBAN', 98, 'male', 13),
        ('step2min_count', 'SFT_US', 87, 'male', 58), ('step2min_count', 'CN_URBAN', 82, 'female', 48),
        ('step2min_count', 'CN_URBAN', 82, 'female', 93), ('step2min_count', 'CN_URBAN', 82, 'female', 105),
        ('sit_reach_cm', 'SFT_US', 62, 'male', -6.35), ('sit_reach_cm', 'SFT_US', 62, 'male', -6.36),
        ('sit_reach_cm', 'CN_URBAN', 76, 'female', -2.6), ('chair30_count', 'CN_URBAN', 70, 'female', 12),
        ('chair30_count', 'SFT_US', 70, 'female', 12), ('back_scratch_cm', 'SFT_US', 72, 'female', -10.16),
        ('back_scratch_cm', 'SFT_US', 72, 'female', -10.17), ('back_scratch_cm', 'SFT_US', 62, 'male', 0.5),
        ('back_scratch_cm', 'CN_URBAN', 90, 'male', -20.0), ('chair30_count', 'SFT_US', 92, 'female', 12)]:
    case('fitness_band', measure=measure, set_name=set_name, age=age, sex=sex, value=value)
for measure, region in [('arm_curl_count', 'asia'), ('arm_curl_count', 'international'),
                        ('chair30_count', 'international'), ('chair30_count', 'asia'), ('tug_s', 'asia')]:
    case('preferred_fitness_set', measure=measure, region=region)
for measure in ('sit_reach_cm', 'chair30_count', 'tug_s'):
    case('fitness_sets', measure=measure)
# Sit-to-stand power and its cut-offs.
case('sts5_power', time5_s=12.0, body_mass_kg=70.0, height_m=1.65, chair_height_m=0.43)
case('sts5_power', time5_s=12.0, body_mass_kg=70.0, height_m=0.86, chair_height_m=0.43)
case('sts5_power', time5_s=None, body_mass_kg=70.0, height_m=1.65, chair_height_m=0.43)
case('sts30_power', count=37, body_mass_kg=73.0, height_m=1.74, chair_height_m=0.45)
case('sts30_power', count=0, body_mass_kg=73.0, height_m=1.74, chair_height_m=0.45)
case('sts_power', body_mass_kg=60.0, height_m=1.6, chair_height_m=0.43, rep_duration_s=1.2)
for measure, value, sex in [('sts5_rel_power_wkg', 2.5, 'male'), ('sts5_rel_power_wkg', 2.51, 'male'),
                            ('sts5_rel_power_wkg', 1.9, 'female'), ('sts30_rel_power_wkg', 2.59, 'male'),
                            ('sts30_rel_power_wkg', 2.59, None), ('chair30_count', 7, None),
                            ('arm_curl_count', 10, None), ('tug_s', 20.0, None)]:
    case('cutoffs_hit', measure=measure, value=value, sex=sex)
for measure, value, sex, age in [('grip_kg', 27.0, 'male', 60.0), ('grip_kg', 27.0, 'male', 70.0),
                                 ('gait_speed_mps', 1.1, None, 70.0), ('chair5_s', 10.5, None, 55.0)]:
    case('cutoffs_hit', measure=measure, value=value, sex=sex, age=age)
(OUT / 'scoring.json').write_text(json.dumps(cases, indent=1))
print(f'scoring: {len(cases)} cases')
