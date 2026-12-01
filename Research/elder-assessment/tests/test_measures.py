# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Video estimates on synthetic recordings with known answers, over several noise seeds.

These show the analysers see what they should, including negative cases (no stands, missing turn, a lost
balance, a hand without tremor). They are unit tests, not evidence of accuracy on real recordings.
"""
import math
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from elder import synth, measures as M

failures = []


def near(name, got, want, tol):
    if got is None or want is None or not (abs(got - want) <= tol):
        failures.append(f'{name}: got {got}, want {want} ± {tol}')


def check(name, cond, info=''):
    if not cond:
        failures.append(f'{name} {info}')


for seed in range(1, 6):
    # Five chair stands, 3D, 45° view, with and without the cue.
    s, a = synth.chair_stands(reps=5, seed=seed, yaw=45)
    r = M.chair_stands(s, 'five', cue=1.0)
    near(f'5x 3D seed {seed}', r.get('time_s'), a['time_to_fifth_from_cue'], 0.35)
    check(f'5x 3D no flags {seed}', 'hands_off_chest' not in r['flags'], r['flags'])
    r = M.chair_stands(s, 'five')
    check(f'5x seat-off start {seed}', r['start_method'] == 'seat_off' and r.get('time_s', 99) < a['time_to_fifth_from_cue'])
    # 2D (YOLO-like), frontal view.
    s, a = synth.chair_stands(reps=5, seed=seed, yaw=-90, mode3d=False)
    r = M.chair_stands(s, 'five', cue=1.0)
    near(f'5x 2D frontal seed {seed}', r.get('time_s'), a['time_to_fifth_from_cue'], 0.35)
    # Only four stands: no five-stand time.
    s, a = synth.chair_stands(reps=4, seed=seed)
    r = M.chair_stands(s, 'five', cue=1.0)
    check(f'4 stands {seed}', not r['ok'] and 'fewer_than_five' in r['flags'] and r['count'] == 4)
    # 30 s chair stands.
    s, a = synth.chair_stands(reps=14, duration=33, rise=0.8, down=0.8, seed=seed)
    r = M.chair_stands(s, 'thirty', cue=1.0)
    check(f'30s count {seed}', r['count'] == a['count_in_30s'], (r['count'], a['count_in_30s']))
    # TUG.
    s, a = synth.tug(seed=seed)
    r = M.tug(s, cue=a['cue'])
    near(f'TUG total {seed}', r.get('time_s'), a['seated_full'] - a['cue'], 0.45)
    near(f'TUG turn start {seed}', r.get('stand_s', 0) + r.get('walk_out_s', -99), a['heading30'], 0.3)
    check(f'TUG steps {seed}', 8 <= r.get('steps', 0) <= 22, r.get('steps'))
    # Balance with a lost tandem and single-leg stance.
    s, wins, a = synth.balance(lose={'tandem': 6.5, 'single_leg': 4.0}, seed=seed)
    res = {x['stance']: x for x in M.balance(s, wins)}
    near(f'bal sbs {seed}', res['side_by_side']['hold_s'], 10.0, 0.05)
    check(f'bal sbs full {seed}', res['side_by_side']['held_full'])
    near(f'bal tandem {seed}', res['tandem']['hold_s'], 6.5, 0.4)
    check(f'bal tandem not full {seed}', not res['tandem']['held_full'])
    near(f'bal single {seed}', res['single_leg']['hold_s'], 4.0, 0.4)
    near(f'bal sway {seed}', res['semi_tandem'].get('sway_rms'), 0.61, 0.25)
    # 4 m walk with an InstantHMR-like scale error, rescaled by height.
    s, a = synth.walk(model_scale=1.06, seed=seed)
    r = M.walk(s, cue=a['cue'], height_m=1.65)
    near(f'walk time {seed}', r.get('time_s'), a['time_s'], 0.2)
    near(f'walk steady speed {seed}', r.get('steady_speed_mps'), 1.0, 0.06)
    near(f'walk cadence {seed}', r.get('cadence_spm'), 105.0, 12.0)
    s, a = synth.walk(seed=seed, mode3d=False, total_m=5.0)
    r = M.walk(s, cue=a['cue'], height_m=1.65)
    near(f'walk 2D side view {seed}', r.get('time_s'), a['time_s'], 0.3)
    r = M.walk(s, cue=a['cue'], height_m=None)
    check(f'walk 2D needs height {seed}', 'needs_height_for_2d' in r['flags'])
    s, a = synth.walk(arm_swing=(25.0, 8.0), seed=seed)
    r = M.walk(s, cue=a['cue'], height_m=1.65)
    check(f'arm swing difference {seed}', r.get('arm_swing_difference', 0) > 0.45, r.get('arm_swing_difference'))
    s, a = synth.walk(seed=seed)
    r = M.walk(s, cue=a['cue'], height_m=1.65)
    check(f'arm swing even {seed}', r.get('arm_swing_difference', 1) < 0.15, r.get('arm_swing_difference'))
    # Tremor: 5 Hz rest tremor on the left only; 7 Hz postural on the right.
    s, a = synth.tremor(seed=seed)
    r = M.tremor(s)
    near(f'tremor left freq {seed}', r['sides']['left'].get('frequency_hz'), 5.0, 0.3)
    check(f'tremor left rhythmic {seed}', r['sides']['left'].get('rhythmic'))
    check(f'tremor right none {seed}', not r['sides']['right'].get('rhythmic'))
    s, a = synth.tremor(posture='forward', freq_left=None, amp_left_mm=0, freq_right=7.0, amp_right_mm=4.0, seed=seed)
    r = M.tremor(s)
    near(f'tremor right freq {seed}', r['sides']['right'].get('frequency_hz'), 7.0, 0.3)
    check(f'tremor right rhythmic {seed}', r['sides']['right'].get('rhythmic'))
    s, a = synth.tremor(fps=15.0, seed=seed)
    check(f'tremor 15 fps abstains {seed}', 'frame_rate_too_low' in M.tremor(s)['flags'])

# ---- Senior Fitness Test items, the TUG turn, the hips' rise, and a recorded up.
for seed in range(1, 6):
    # 30 s arm curl: 3D at 30°, the arm found by its movement; then the left arm; then 2D from the side.
    s, a = synth.arm_curl(seed=seed, yaw=30.0)
    r = M.arm_curl(s, cue=a['cue'])
    check(f'curl 3D {seed}', r['ok'] and r['count'] == a['count'] and r['side'] == 'right' and r['flags'] == [],
          (r.get('count'), a['count'], r['side'], r['flags']))
    near(f'curl top angle {seed}', r.get('top_angle_deg'), 40.0, 4.0)
    s, a = synth.arm_curl(seed=seed, side='left', yaw=-30.0)
    r = M.arm_curl(s, cue=a['cue'])
    check(f'curl left {seed}', r['side'] == 'left' and r['count'] == a['count'], (r['side'], r.get('count'), a['count']))
    s, a = synth.arm_curl(seed=seed, mode3d=False)
    r = M.arm_curl(s, cue=a['cue'], side='right')
    check(f'curl 2D side {seed}', r['count'] == a['count'] and 'view_dependent_2d' in r['flags'], (r.get('count'), a['count']))
    # Curls that stop short of the top do not count.
    s, a = synth.arm_curl(seed=seed, partial=(3, 8, 12))
    r = M.arm_curl(s, cue=a['cue'])
    check(f'curl partial {seed}', r['count'] == a['count'] == 14, (r.get('count'), a['count']))
    # The 30 s end with the arm more than halfway up (counts), and only just started up (does not).
    s, a = synth.arm_curl(seed=seed, reaction=1.6)
    r = M.arm_curl(s, cue=a['cue'])
    check(f'curl halfway {seed}', a['halfway'] and r['count'] == a['count'] == 17 and 'last_curl_halfway' in r['flags'],
          (r.get('count'), a['count'], r['flags']))
    s, a = synth.arm_curl(seed=seed, reaction=1.85)
    r = M.arm_curl(s, cue=a['cue'])
    check(f'curl not halfway {seed}', not a['halfway'] and r['count'] == a['count'] == 16 and 'last_curl_halfway' not in r['flags'],
          (r.get('count'), a['count'], r['flags']))
    s, a = synth.arm_curl(seed=seed, upper_arm_swing_deg=40.0)
    check(f'curl upper arm swinging {seed}', 'upper_arm_moving' in M.arm_curl(s, cue=a['cue'])['flags'])
    s, a = synth.arm_curl(seed=seed)
    r = M.arm_curl(s)
    check(f'curl onset start {seed}', r['start_method'] == 'onset' and r['count'] == 17, (r['start_method'], r.get('count')))
    s, a = synth.arm_curl(seed=seed, curls=8)
    check(f'curl short clip {seed}', 'clip_shorter_than_30s' in M.arm_curl(s, cue=a['cue'])['flags'])

    # 2 min step: right-knee lifts reaching the target, some below it, 3D at 30°, 2D from the front and side.
    s, a = synth.step_in_place(seed=seed, low=(3, 10, 20))
    r = M.step_in_place(s, cue=a['cue'])
    check(f'step 3D {seed}', r['ok'] and r['count'] == a['right_reaching'] and r['left_count'] == a['left_reaching']
          and r['right_short'] == 3 and r['up_method'] == 'standing' and r['flags'] == [],
          (r.get('count'), a['right_reaching'], r.get('left_count'), r.get('right_short'), r['up_method'], r['flags']))
    near(f'step peak rise {seed}', r.get('right_median_peak_rise'), 0.75, 0.04)
    near(f'step lifts per min {seed}', r.get('lifts_per_min'), 100.0, 3.0)
    s, a = synth.step_in_place(seed=seed, low=(5,), yaw=0.0, mode3d=False)
    r = M.step_in_place(s, cue=a['cue'])
    check(f'step 2D side {seed}', r['count'] == a['right_reaching'] and r['right_short'] == 1
          and 'view_dependent_2d' in r['flags'], (r.get('count'), a['right_reaching'], r.get('right_short')))
    s, a = synth.step_in_place(seed=seed, low=(5,), yaw=-90.0, mode3d=False)
    r = M.step_in_place(s, cue=a['cue'])
    check(f'step 2D front reads low {seed}', 'view_dependent_2d' in r['flags'] and r['right_median_peak_rise'] < 0.70,
          r.get('right_median_peak_rise'))
    s, a = synth.step_in_place(seed=seed, low=tuple(range(0, 60, 2)))
    r = M.step_in_place(s, cue=a['cue'])
    check(f'step often short {seed}', 'right_knee_often_short' in r['flags'] and r['count'] == a['right_reaching'],
          (r['flags'], r.get('count'), a['right_reaching']))
    s, a = synth.step_in_place(seed=seed, pause=(40.0, 55.0))
    r = M.step_in_place(s, cue=a['cue'])
    check(f'step pause {seed}', r['count'] == a['right_reaching'] and r['longest_pause_s'] >= 15.0,
          (r.get('count'), a['right_reaching'], r.get('longest_pause_s')))
    r = M.step_in_place(s)
    check(f'step first-lift start {seed}', r['start_method'] == 'first_lift' and r['ok'])

    # Chair sit-and-reach: two trials; the left leg; a trial whose knee bends at the end.
    s, a = synth.sit_reach(seed=seed)
    r = M.sit_reach(s)
    near(f'reach best {seed}', r.get('reach_cm'), 2.0, 0.6)
    check(f'reach trials {seed}', len(r['trials']) == 2 and r['flags'] == [] and r['side'] == 'right'
          and all(t['flags'] == [] for t in r['trials']), (r['trials'], r['flags']))
    near(f'reach trial 1 {seed}', r['trials'][0]['reach_cm'] if r['trials'] else None, -4.0, 0.6)
    s, a = synth.sit_reach(reaches=(-0.12, -0.09), side='left', seed=seed)
    r = M.sit_reach(s)
    check(f'reach left leg {seed}', r['side'] == 'left')
    near(f'reach left best {seed}', r.get('reach_cm'), -9.0, 0.6)
    s, a = synth.sit_reach(reaches=(0.0, 0.05), bend_trial=1, seed=seed)
    r = M.sit_reach(s)
    near(f'reach knee bent keeps straight score {seed}', r.get('reach_cm'), 5.0, 0.6)
    check(f'reach knee bent flagged {seed}', len(r['trials']) == 2 and 'knee_bent' in r['trials'][1]['flags']
          and r['trials'][1]['peak_reach_cm'] > 8.0, r['trials'])
    s, a = synth.sit_reach(seed=seed, mode3d=False)
    check(f'reach 2D abstains {seed}', 'needs_3d' in M.sit_reach(s)['flags'])
    # Two practice reaches first (the first one the best): the result is the better of the last two.
    s, a = synth.sit_reach(reaches=(0.06, -0.02, 0.01, 0.03), seed=seed)
    r = M.sit_reach(s)
    near(f'reach last two {seed}', r.get('reach_cm'), 3.0, 0.6)
    check(f'reach practice flagged {seed}', len(r['trials']) == 4 and 'more_than_two_reaches' in r['flags'], r['flags'])

    # One-leg stances on each leg; the left one lost; a recording where the wrong foot was lifted.
    s, wins, a = synth.balance(stances=('tandem', 'single_leg_right', 'single_leg_left'), lose={'single_leg_left': 4.2},
                               seed=seed, lift={'single_leg_right': 'r'} if seed == 5 else None)
    res = {x['stance']: x for x in M.balance(s, wins)}
    near(f'one leg right {seed}', res['single_leg_right']['hold_s'], 10.0, 0.05)
    near(f'one leg left {seed}', res['single_leg_left']['hold_s'], 4.2, 0.4)
    check(f'one leg lifted foot {seed}', res['single_leg_left'].get('lifted') == 'right'
          and res['single_leg_right'].get('lifted') == ('right' if seed == 5 else 'left'), (res['single_leg_right'], res['single_leg_left']))
    check(f'one leg wrong foot flag {seed}', ('other_foot_lifted' in res['single_leg_right']['flags']) == (seed == 5)
          and 'other_foot_lifted' not in res['single_leg_left']['flags'])

    # Turn on the spot: right then back to the left, at several step counts and facing directions; without cues.
    for turns, yaw in (((('right', 4, 2.0), ('left', 3, 1.6)), -90.0), ((('left', 6, 3.6), ('right', 2, 1.2)), 0.0),
                       ((('right', 5, 2.5), ('left', 5, 3.0)), 135.0)):
        s, cues, a = synth.turn_in_place(turns=turns, yaw=yaw, seed=seed, fps=20.0 if seed % 2 else 30.0)
        r = M.turn_in_place(s, cues)
        got = [(t.get('direction'), t.get('steps')) for t in r['turns']]
        check(f'turn steps {turns} {seed}', r['ok'] and got == [(x['direction'], x['steps']) for x in a], (got, r['flags']))
        for t, x, c in zip(r['turns'], a, cues):
            near(f'turn time {turns} {seed}', t.get('turn_s'), x['last_land'] - x['first_lift'], 0.25)
            near(f'turn from cue {turns} {seed}', t.get('from_cue_s'), x['last_land'] - c, 0.25)
            near(f'turn angle {turns} {seed}', t.get('angle_deg'), 180.0, 8.0)
    s, cues, a = synth.turn_in_place(seed=seed)
    r = M.turn_in_place(s)
    check(f'turn without cues {seed}', [(t.get('direction'), t.get('steps')) for t in r['turns']] == [('right', 4), ('left', 3)], r['turns'])
    s, wins, _ = synth.balance(stances=('side_by_side',), seed=seed)
    r = M.turn_in_place(s, [1.0])
    check(f'no turn {seed}', not r['ok'] and 'turn_not_found' in r['turns'][0]['flags'] and 'no_turn' in r['flags'], r)
    s, cues, a = synth.turn_in_place(seed=seed, mode3d=False)
    check(f'turn 2D abstains {seed}', 'needs_3d' in M.turn_in_place(s, cues)['flags'])

    # Back scratch: right hand over, two trials; left hand over after two practice attempts; fingers apart sideways.
    s, a = synth.back_scratch(seed=seed)
    r = M.back_scratch(s)
    near(f'scratch best {seed}', r.get('score_cm'), 2.0, 1.0)
    near(f'scratch trial 1 {seed}', r['trials'][0]['score_cm'] if r['trials'] else None, -6.0, 1.0)
    check(f'scratch right {seed}', r['side'] == 'right' and r['side_method'] == 'elbow' and r['flags'] == [], (r['side'], r['flags']))
    s, a = synth.back_scratch(over='left', trials=(-0.10, -0.08, -0.03, -0.05), seed=seed)
    r = M.back_scratch(s)
    near(f'scratch last two {seed}', r.get('score_cm'), -3.0, 1.0)
    check(f'scratch left practice {seed}', r['side'] == 'left' and len(r['trials']) == 4 and 'more_than_two_attempts' in r['flags'], r['flags'])
    s, a = synth.back_scratch(trials=(-0.15, -0.12), sideways=0.08, seed=seed)
    r = M.back_scratch(s)
    near(f'scratch sideways keeps score {seed}', r.get('score_cm'), -12.0, 1.0)
    check(f'scratch sideways flagged {seed}', all('fingers_apart_sideways' in t['flags'] for t in r['trials']), r['trials'])
    s, a = synth.back_scratch(seed=seed, mode3d=False)
    check(f'scratch 2D abstains {seed}', 'needs_3d' in M.back_scratch(s)['flags'])
    s, wins, _ = synth.balance(stances=('side_by_side',), seed=seed)
    check(f'scratch none {seed}', 'no_attempt' in M.back_scratch(s)['flags'])

    # TUG turn: 3 to 6 steps; a slow turn; a 2D track has no turn.
    for n_steps, t_s in ((3, 1.6), (4, 1.6), (6, 1.6), (6, 3.0)):
        s, a = synth.tug(seed=seed, turn_steps=n_steps, turn_s=t_s)
        r = M.tug(s, cue=a['cue'])
        check(f'TUG turn steps {n_steps} in {t_s}s {seed}', r.get('turn_steps') == n_steps, (r.get('turn_steps'), r['flags']))
    s, a = synth.tug(seed=seed, mode3d=False)
    check(f'TUG 2D no turn steps {seed}', 'turn_steps' not in M.tug(s, cue=a['cue']))

    # Chair stands: how far and fast the hips rise (3D only).
    s, a = synth.chair_stands(reps=5, seed=seed, yaw=45)
    r = M.chair_stands(s, 'five', cue=1.0)
    check(f'rise height {seed}', 0.30 <= r.get('rise_height_m', 0) <= 0.42, r.get('rise_height_m'))
    near(f'rise velocity {seed}', r.get('rise_velocity_mps'), r.get('rise_height_m', 0) / r.get('median_rise_s', 1), 0.05)
    check(f'rise times {seed}', len(r.get('rise_times_s', [])) == 5)

# No gravity is used: the same recordings seen by a camera tilted up or down give the same answers.
def tilted(s, deg):
    c, sn = math.cos(math.radians(deg)), math.sin(math.radians(deg))
    rot = lambda q: (q[0], q[1] * c - q[2] * sn, q[1] * sn + q[2] * c)
    s.xyz = [[rot(q) if all(v == v for v in q) else q for q in row] for row in s.xyz]
    return s


for deg in (-10.0, 10.0):
    s, a = synth.step_in_place(seed=3, low=(3,))
    r = M.step_in_place(tilted(s, deg), cue=a['cue'])
    check(f'step tilted {deg}', r['up_method'] == 'standing' and r['count'] == a['right_reaching'], (r['up_method'], r.get('count')))
    s, a = synth.sit_reach(seed=3)
    near(f'reach tilted {deg}', M.sit_reach(tilted(s, deg)).get('reach_cm'), 2.0, 0.6)
    s, a = synth.back_scratch(seed=3)
    near(f'scratch tilted {deg}', M.back_scratch(tilted(s, deg)).get('score_cm'), 2.0, 1.0)
    s, cues, a = synth.turn_in_place(seed=3)
    check(f'turn tilted {deg}', [(t.get('direction'), t.get('steps')) for t in M.turn_in_place(tilted(s, deg), cues)['turns']]
          == [('right', 4), ('left', 3)])
    s, a = synth.chair_stands(reps=5, seed=3, yaw=45)
    near(f'chair tilted {deg}', M.chair_stands(tilted(s, deg), 'five', cue=1.0).get('time_s'), a['time_to_fifth_from_cue'], 0.35)
    s, a = synth.arm_curl(seed=3, yaw=30.0)
    check(f'curl tilted {deg}', M.arm_curl(tilted(s, deg), cue=a['cue']).get('count') == a['count'])

# Arms used to push up: wrists at the knees during the rises.
s, a = synth.chair_stands(reps=5, seed=9)
import elder.series as S
for i, row in enumerate(s.xyz):
    if all(v == v for v in row[S.IDX['lKnee']]) and all(v == v for v in row[S.IDX['rKnee']]):
        row[S.IDX['lWrist']] = row[S.IDX['lKnee']]
        row[S.IDX['rWrist']] = row[S.IDX['rKnee']]
check('hands off chest flagged', 'hands_off_chest' in M.chair_stands(s, 'five', cue=1.0)['flags'])

if failures:
    print('\n'.join(failures))
    print(f'FAIL: {len(failures)}')
    sys.exit(1)
print('PASS: video estimates on synthetic recordings, 5 seeds (chair stands 3D/2D, 30 s count, hip rise, TUG and '
      'phases, turn steps, balance holds and sway, 4 m walk 3D/2D with scaling, arm swing, tremor frequency, '
      'arm curl count and halfway rule, 2 min step count, chair sit-and-reach with practice, one-leg stances on '
      'each leg, turn on the spot, back scratch, tilted camera, abstentions)')
