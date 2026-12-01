"""Live events (elder/live.py) on synthetic movers seen as YOLO26n would see them: 2D, about 15 frames a second,
dropped frames, pixel noise, the phone in front, at 45° or at the side."""

import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..'))

from elder import live, synth                                   # noqa: E402
from elder.synth import Build, UP, camera, facing, pose, smoothstep, v_add, v_cross, v_mul   # noqa: E402

FAILS = []


def check(ok, msg):
    if not ok:
        FAILS.append(msg)


PORTRAIT = dict(width=720, height=1280, hfov_deg=42)        # the near station: upright phone, whole body
LANDSCAPE = dict(width=1280, height=720, hfov_deg=69)       # the walking station: phone on its side


def ready(frames, posture, until=1e9):
    r = live.Ready(posture)
    for t, j in frames:
        if t > until:
            break
        if r.update(t, j):
            break
    return r


def fall_series(direction_yaw=0.0, t_fall=3.0, fall_s=0.8, dur=8.0, seed=1, base=(0.0, 0.0, -2.6), yaw=-90.0,
                gone_after=None):
    """Standing facing the camera, then falling over towards direction_yaw and lying still; gone_after: unseen
    from that many seconds after the fall starts (out of the picture)."""
    b = Build(1.65)
    f = facing(yaw)
    d = facing(direction_yaw)
    r = v_cross(f, UP)
    L = b.thigh + b.shank
    times, frames = [], []
    for i in range(int(dur * 30)):
        t = i / 30
        u = smoothstep((t - t_fall) / fall_s) if t >= t_fall else 0.0
        ang = math.radians(88.0 * u)
        ank = (v_add(v_add(base, v_mul(r, -b.hip_half)), (0, b.ankle_h, 0)),
               v_add(v_add(base, v_mul(r, b.hip_half)), (0, b.ankle_h, 0)))
        foot = v_add(base, (0, b.ankle_h, 0))
        pelvis = v_add(foot, v_add(v_mul(UP, L * 0.99 * math.cos(ang)), v_mul(d, L * 0.99 * math.sin(ang))))
        pelvis = (pelvis[0], max(pelvis[1], 0.1), pelvis[2])
        frames.append(pose(b, pelvis, d if u > 0 else f, ank, 88.0 * u if u > 0 else 0.0))
        times.append(t)
    s = camera(times, frames, seed=seed)
    if gone_after is not None:
        nan = (float('nan'),) * 3
        s.xyz = [row if t < t_fall + gone_after else [nan] * len(row) for t, row in zip(s.times, s.xyz)]
    return s


def standing_at(x_m, z_m, yaw, seed, seconds=1.5, heels=True):
    """Standing still on a line at x_m facing the walking direction (yaw): the calibration of the end line, with the
    heels on it (heels=False: the toes touching it, as at the start)."""
    b = Build(1.65)
    f = facing(yaw)
    rr = v_cross(f, UP)
    g = v_add((x_m, 0.0, z_m), v_mul(f, 0.05 if heels else -0.15))
    ank = (v_add(v_add(g, v_mul(rr, -b.hip_half)), (0, b.ankle_h, 0)),
           v_add(v_add(g, v_mul(rr, b.hip_half)), (0, b.ankle_h, 0)))
    pel = v_add(g, (0, b.ankle_h + (b.shank + b.thigh) * 0.98, 0))
    n = int(seconds * 30)
    return camera([i / 30 for i in range(n)], [pose(b, pel, f, ank, 3.0) for _ in range(n)], seed=seed)


def test_ready():
    for seed in (1, 2, 3):
        s, _ = synth.chair_stands(reps=5, yaw=-90, seed=seed, cue=2.5)
        fr = live.project(s, seed=seed, **PORTRAIT)
        r = ready(fr, 'seated', 2.5)
        check(r.ready_at is not None and r.ready_at <= 2.2, f'ready seated seed {seed}: {r.ready_at}')
        r = ready(fr, 'standing', 2.5)
        check(r.ready_at is None, f'seated taken for standing, seed {seed}')
        # Moving (the chair stands themselves) is never "ready"
        r = ready([f for f in fr if 3.2 <= f[0] <= 9.0], 'seated')
        check(r.ready_at is None, f'ready while moving, seed {seed}: {r.ready_at}')


def test_stands():
    for yaw in (-90, -45, 0):
        for seed in (1, 2, 3, 4, 5):
            s, ans = synth.chair_stands(reps=5, yaw=yaw, seed=seed, cue=2.5)
            fr = live.project(s, seed=seed, **PORTRAIT)
            r = ready([f for f in fr if f[0] < 2.5], 'seated')
            st = live.Stands(r.ref, target=5)
            for t, j in fr:
                if t >= 2.5:
                    st.update(t, j)
            check(len(st.times) == 5, f'stands yaw {yaw} seed {seed}: {len(st.times)}')
            errs = [abs(a - b) for a, b in zip(st.times, ans['stand_times'])]
            check(errs and max(errs) <= 0.25, f'stand times yaw {yaw} seed {seed}: {errs}')
            check(st.done_at is not None and abs(st.done_at - ans['stand_times'][4]) <= 0.25,
                  f'fifth stand yaw {yaw} seed {seed}: {st.done_at}')
            check(st.arms_used_at is None, f'arms flagged with crossed arms, yaw {yaw} seed {seed}')
    # 30 s: stands counted up to 30 s after the cue
    for seed in (1, 2, 3):
        s, ans = synth.chair_stands(reps=14, yaw=-45, seed=seed, cue=2.5, duration=35.0)
        fr = live.project(s, seed=seed, **PORTRAIT)
        r = ready([f for f in fr if f[0] < 2.5], 'seated')
        st = live.Stands(r.ref)
        for t, j in fr:
            if 2.5 <= t <= 2.5 + 30.0 + 1.2:
                st.update(t, j)
        n = sum(1 for x in st.times if x <= 2.5 + 30.0)
        check(n == ans['count_in_30s'], f'30 s count seed {seed}: {n} vs {ans["count_in_30s"]}')
    # The arms by the sides instead of crossed
    for yaw in (-90, -45, 0):
        s, _ = synth.chair_stands(reps=5, yaw=yaw, seed=2, cue=2.5, arms='side')
        fr = live.project(s, seed=2, **PORTRAIT)
        r = ready([f for f in fr if f[0] < 2.5], 'seated')
        st = live.Stands(r.ref, target=5)
        for t, j in fr:
            if t >= 2.5:
                st.update(t, j)
        check(st.arms_used_at is not None, f'arms by the sides not flagged, yaw {yaw}')


def test_tug():
    for seed in (1, 2, 3, 4, 5):
        for speed in (0.6, 0.9, 1.2):
            s, ans = synth.tug(seed=seed, cue=2.5, speed=speed)
            fr = live.project(s, seed=seed, **LANDSCAPE)
            r = ready(fr, 'seated', 2.5)
            tg = live.TUG(r.ref, r.hips)
            for t, j in fr:
                if t >= 2.5:
                    tg.update(t, j)
            check(tg.end_at is not None and abs(tg.end_at - ans['seated_full']) <= 0.45,
                  f'TUG end seed {seed} speed {speed}: {tg.end_at} vs {ans["seated_full"]}')
            check(tg.rose_at is not None and tg.rose_at < ans['stand'], f'TUG rise seed {seed}')


def test_walk():
    for seed in (1, 2, 3, 4, 5):
        for speed in (0.6, 1.0, 1.3):
            s, ans = synth.walk(seed=seed, cue=2.5, speed=speed)
            fr = live.project(s, seed=seed, **LANDSCAPE)
            start_x = live.stand_place([f for f in fr if f[0] < 2.5])
            end_x = live.stand_place(live.project(standing_at(1.5, -4.5, 0.0, seed), seed=seed + 100, **LANDSCAPE))
            lc = live.LineCross(start_x, end_x)
            for t, j in fr:
                if t >= 2.5:
                    lc.update(t, j)
            truth = ans['time_s'] + ans['cue']
            check(lc.cross_at is not None and abs(lc.cross_at - truth) <= 0.25,
                  f'walk crossing seed {seed} speed {speed}: {lc.cross_at} vs {truth}')


def test_balance():
    for seed in (1, 2, 3):
        for yaw in (-90, -45):
            s, wins, _ = synth.balance(stances=('side_by_side', 'semi_tandem', 'tandem'), lose={'tandem': 6.5},
                                       seed=seed, yaw=yaw)
            fr = live.project(s, seed=seed, **PORTRAIT)
            r = ready(fr, 'standing')
            for w in wins:
                st = live.Stance(r.ref, w['start'])
                for t, j in fr:
                    if w['start'] <= t <= w['start'] + 10.0:
                        st.update(t, j)
                if w['stance'] == 'tandem':
                    check(st.lost_at is not None and 0 <= st.lost_at - (w['start'] + 6.5) <= 0.6,
                          f'tandem loss seed {seed} yaw {yaw}: {st.lost_at}')
                else:
                    check(st.lost_at is None, f'{w["stance"]} lost seed {seed} yaw {yaw}: {st.lost_at}')


def test_step():
    for seed in (1, 2, 3):
        for yaw in (-90, -45, 30):
            s, ans = synth.step_in_place(seed=seed, yaw=yaw, cue=2.5, low=(3, 7, 20), seconds=60)
            fr = live.project(s, seed=seed, **PORTRAIT)
            kl = live.KneeLifts([f for f in fr if f[0] < 2.5])
            for t, j in fr:
                if 2.5 < t <= 62.5:
                    kl.update(t, j)
            check(abs(len(kl.times) - ans['right_reaching']) <= 1,
                  f'knee lifts seed {seed} yaw {yaw}: {len(kl.times)} vs {ans["right_reaching"]}')


def test_curls():
    for seed in (1, 2, 3):
        for yaw in (0, -45, -90):
            s, ans = synth.arm_curl(seed=seed, yaw=yaw, cue=2.5, partial=(4, 9))
            fr = live.project(s, seed=seed, **PORTRAIT)
            c = live.Curls([f for f in fr if f[0] < 2.5])
            for t, j in fr:
                if 2.5 < t <= 32.5:
                    c.update(t, j)
            check(len(c.times) == ans['count'], f'curls seed {seed} yaw {yaw}: {len(c.times)} vs {ans["count"]}')


def test_falls():
    for direction in (0, 90, 180, -90, -45, 135):
        for seed in (1, 2):
            fr = live.project(fall_series(direction_yaw=direction, seed=seed), seed=seed, **PORTRAIT)
            r = ready(fr, 'standing', 3.0)
            fd = live.Fall(r.ref)
            for t, j in fr:
                if t > 2.0:
                    fd.update(t, j)
            check(fd.alarm_at is not None and fd.alarm_at - 3.0 <= 2.2,
                  f'fall towards {direction} seed {seed}: {fd.alarm_at}')
    # Falling out of the picture
    fr = live.project(fall_series(direction_yaw=0, seed=3, gone_after=0.5), seed=3, **PORTRAIT)
    r = ready(fr, 'standing', 3.0)
    fd = live.Fall(r.ref)
    for t, j in fr:
        if t > 2.0:
            fd.update(t, j)
    check(fd.alarm_at is not None and fd.alarm_at - 3.0 <= 3.0, f'fall out of view: {fd.alarm_at}')
    # Never during the tests themselves
    cases = []
    for yaw in (-90, -45, 0):
        cases.append(('stands', synth.chair_stands(reps=5, yaw=yaw, seed=1, cue=2.5)[0], 'seated', PORTRAIT))
        cases.append(('sit_reach', synth.sit_reach(seed=1, yaw=yaw)[0], 'seated', PORTRAIT))
        cases.append(('back_scratch', synth.back_scratch(seed=1, yaw=yaw)[0], 'standing', PORTRAIT))
        cases.append(('curls', synth.arm_curl(seed=1, cue=2.5, yaw=yaw)[0], 'seated', PORTRAIT))
        cases.append(('step', synth.step_in_place(seed=1, cue=2.5, seconds=40, yaw=yaw)[0], 'standing', PORTRAIT))
    cases.append(('tug', synth.tug(seed=1, cue=2.5)[0], 'seated', LANDSCAPE))
    cases.append(('walk', synth.walk(seed=1, cue=2.5)[0], 'standing', LANDSCAPE))
    cases.append(('balance', synth.balance(seed=1)[0], 'standing', PORTRAIT))
    cases.append(('tremor', synth.tremor(seed=1)[0], None, PORTRAIT))
    for name, s, post, cam in cases:
        fr = live.project(s, seed=1, **cam)
        r = ready(fr, post)
        check(r.ready_at is not None, f'{name}: never ready')
        fd = live.Fall(r.ref)
        for t, j in fr:
            fd.update(t, j)
        check(fd.alarm_at is None, f'{name}: false fall alarm at {fd.alarm_at}')


if __name__ == '__main__':
    for name, fn in list(globals().items()):
        if name.startswith('test_') and callable(fn):
            fn()
    if FAILS:
        print('FAIL')
        for f in FAILS:
            print('  -', f)
        sys.exit(1)
    print('PASS: live events')
