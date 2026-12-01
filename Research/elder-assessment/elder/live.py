"""Live events for the unattended mode (one iPhone on a stand, a TV as the screen, nobody beside the person).

While a test runs, the phone has to notice what a helper would: that the person is in place and still, each full
stand, when to say Stop, the end of a walk, a step out of a balance position, a knee reaching its target, and
someone who may have fallen. These detectors read the live 2D pose (YOLO26n, COCO-17, about 15 frames a second,
the person picked out by the tracker) and only run the test and propose its start and end for a person to review
frame by frame. The measurements themselves still come from the recorded video (measures.py, neuro.py).

Coordinates: x × aspect and y, both in units of the picture's height, y down (as synth.camera's 2D output). A frame
is (t, joints) with joints a list of 17 (x, y) pairs in COCO order, NaN where a joint was not seen.

Every length is in units of the person's torso (shoulder midpoint to hip midpoint) measured while they were still
in the starting position (`Ready`), so the rules do not depend on the distance from the camera. The thresholds
are product defaults chosen on synthetic movers seen from the front, at 45° and from the side; they are to be
checked on real people before anything is read from them.

Swift port: MoveWell/Assessment/LiveEvents.swift (line by line; parity fixtures live_*.json)."""

import math
from typing import Optional

NAN = float('nan')

COCO = ['nose', 'lEye', 'rEye', 'lEar', 'rEar', 'lShoulder', 'rShoulder', 'lElbow', 'rElbow', 'lWrist', 'rWrist',
        'lHip', 'rHip', 'lKnee', 'rKnee', 'lAnkle', 'rAnkle']
CI = {n: i for i, n in enumerate(COCO)}

LIVE_PARAMS = {
    # Ready: the starting position held still
    'ready_hold_s': 2.0,
    'ready_still_torso': 0.08,       # hips and shoulders stay within this of where they were
    'ready_min_frames': 8,
    'ready_gap_s': 0.5,
    # Seated or standing: (knee − hip) height over the torso; with the knees unseen, (ankle − hip)
    'seated_ratio': 0.45,
    'standing_ratio': 0.62,
    'seated_ankle_ratio': 1.3,
    'standing_ankle_ratio': 1.6,
    # A full stand: standing, the torso back to its seated length (not leaning towards the camera) and upright
    'upright_torso': 0.85,
    'upright_deg': 30.0,
    'stand_top_torso': 0.03,
    'stand_down_torso': 0.1,
    'stand_window_s': 1.2,
    # Arms used to stand: a wrist at or below the hips for this long while not seated
    'hands_low_torso': -0.1,
    'hands_low_s': 0.3,
    # TUG: the hips this far from the chair before sitting down again ends the test
    'tug_away_torso': 2.0,
    # Walk: an ankle past the calibrated line on two frames in a row
    'cross_frames': 2,
    # Balance: an ankle this far from where it was = a step
    'step_torso': 0.25,
    'step_frames': 2,
    'balance_settle_s': 0.4,
    # Step in place: the knee's rise as a share of the standing thigh's height (measures.py: 0.55 counts)
    'knee_target': 0.55,
    'knee_reset': 0.25,
    # Arm curl: wrist-to-shoulder distance as a share of the arm hanging straight
    'curl_top': 0.5,
    'curl_bottom': 0.8,
    # Fall: hips near the floor, or the body lying, for this long; or the person gone after dropping fast
    'fall_hip_ratio': 0.45,
    'fall_lean_deg': 65.0,
    'fall_lean_hip_ratio': 0.75,
    'fall_flat_hip_ratio': 0.7,
    'fall_flat_shoulder_ratio': 1.2,
    'fall_s': 1.0,
    'fall_drop_speed': 1.5,
    'fall_lost_s': 2.0,
}


# MARK: - points

def finite(p) -> bool:
    return p is not None and p[0] == p[0] and p[1] == p[1]


def pt(j, name):
    p = j[CI[name]]
    return p if finite(p) else None


def mid(a, b):
    if a is not None and b is not None:
        return ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
    if a is not None:
        return a
    return b


def pair(j, name):
    """Midpoint of the left and right joint (either one alone when the other is unseen)."""
    return mid(pt(j, 'l' + name), pt(j, 'r' + name))


def dist(a, b) -> float:
    return math.hypot(a[0] - b[0], a[1] - b[1])


def torso(j) -> float:
    s, h = pair(j, 'Shoulder'), pair(j, 'Hip')
    if s is None or h is None:
        return NAN
    return dist(s, h)


def lean_deg(j) -> float:
    """The trunk's angle from upright in the picture (0 = upright), NaN when unseen."""
    s, h = pair(j, 'Shoulder'), pair(j, 'Hip')
    if s is None or h is None:
        return NAN
    dx, dy = s[0] - h[0], h[1] - s[1]
    return math.degrees(math.atan2(abs(dx), dy))


def median(xs: list[float]) -> float:
    v = sorted(x for x in xs if x == x)
    if not v:
        return NAN
    n = len(v)
    return v[n // 2] if n % 2 else (v[n // 2 - 1] + v[n // 2]) / 2


# MARK: - seated or standing

def posture_ratio(j, ref: float):
    """('knee' | 'ankle', ratio) or None."""
    h = pair(j, 'Hip')
    if h is None or not (ref > 0):
        return None
    k = pair(j, 'Knee')
    if k is not None:
        return 'knee', (k[1] - h[1]) / ref
    a = pair(j, 'Ankle')
    if a is not None:
        return 'ankle', (a[1] - h[1]) / ref
    return None


class Posture:
    """'seated' / 'standing' with hysteresis (None until one is clear)."""

    def __init__(self, ref: float, params=None):
        self.ref = ref
        self.p = params or LIVE_PARAMS
        self.state = None

    def update(self, j):
        r = posture_ratio(j, self.ref)
        if r is None:
            return self.state
        kind, v = r
        lo = self.p['seated_ratio'] if kind == 'knee' else self.p['seated_ankle_ratio']
        hi = self.p['standing_ratio'] if kind == 'knee' else self.p['standing_ankle_ratio']
        if self.state != 'standing' and v > hi:
            self.state = 'standing'
        elif self.state != 'seated' and v < lo:
            self.state = 'seated'
        return self.state

    def full_stand(self, j) -> bool:
        """Standing, upright: the torso back to its seated length and within upright_deg of vertical."""
        if self.state != 'standing':
            return False
        t, a = torso(j), lean_deg(j)
        return t == t and t >= self.p['upright_torso'] * self.ref and a == a and a <= self.p['upright_deg']


# MARK: - ready

class Ready:
    """The starting position ('seated', 'standing' or None for either) held still for ready_hold_s. Gives the
    reference torso length (the median over the hold) and the hips' place."""

    def __init__(self, posture: Optional[str], params=None):
        self.want = posture
        self.p = params or LIVE_PARAMS
        self.win = []                   # (t, hips, shoulders, torso)
        self.ready_at = None
        self.ref = NAN
        self.hips = None

    def update(self, t: float, j) -> bool:
        if self.ready_at is not None:
            return True
        h, s, tl = pair(j, 'Hip'), pair(j, 'Shoulder'), torso(j)
        if h is None or s is None or not (tl > 0):
            # A missed frame or two is fine; half a second unseen starts again
            if self.win and t - self.win[-1][0] > self.p['ready_gap_s']:
                self.win = []
            return False
        if self.win and t - self.win[-1][0] > self.p['ready_gap_s']:
            self.win = []
        self.win.append((t, h, s, tl))
        while self.win and t - self.win[0][0] > self.p['ready_hold_s']:
            self.win.pop(0)
        if len(self.win) < self.p['ready_min_frames'] or t - self.win[0][0] < self.p['ready_hold_s'] * 0.9:
            return False
        ref = median([w[3] for w in self.win])
        hx = sum(w[1][0] for w in self.win) / len(self.win)
        hy = sum(w[1][1] for w in self.win) / len(self.win)
        sx = sum(w[2][0] for w in self.win) / len(self.win)
        sy = sum(w[2][1] for w in self.win) / len(self.win)
        lim = self.p['ready_still_torso'] * ref
        for w in self.win:
            if dist(w[1], (hx, hy)) > lim or dist(w[2], (sx, sy)) > lim:
                return False
        if self.want is not None:
            post = Posture(ref, self.p)
            post.update(j)
            if post.state != self.want:
                return False
        self.ready_at = t
        self.ref = ref
        self.hips = (hx, hy)
        return True


# MARK: - chair stands

class Stands:
    """Counts full stands from seated (five-times or 30 seconds), and whether the arms helped. A stand counts once
    the person is up and upright; its time is then moved to when the hips reached the top (the first frame within
    stand_top_torso of their highest point before they start down again, or stand_window_s later), which is when
    a helper's timer stops after the fifth stand (SPPB: fully straightened)."""

    def __init__(self, ref: float, target: Optional[int] = None, params=None):
        self.p = params or LIVE_PARAMS
        self.ref = ref
        self.post = Posture(ref, self.p)
        self.target = target
        self.times = []
        self.armed = False              # seated since the last stand
        self.pending = None             # [time counted, [(t, hip y)…], highest hip y]
        self.rise = []
        self.low_since = None
        self.arms_used_at = None
        self.done_at = None

    def _settle(self):
        counted, track, top = self.pending
        self.pending = None
        when = counted
        for t, y in track:
            if y <= top + self.p['stand_top_torso'] * self.ref:
                when = t
                break
        self.times.append(when)
        if self.target is not None and len(self.times) >= self.target and self.done_at is None:
            self.done_at = when

    def update(self, t: float, j):
        state = self.post.update(j)
        h = pair(j, 'Hip')
        if self.pending is not None:
            if h is not None:
                self.pending[1].append((t, h[1]))
                self.pending[2] = min(self.pending[2], h[1])
            going_down = h is not None and h[1] > self.pending[2] + self.p['stand_down_torso'] * self.ref
            if going_down or state == 'seated' or t - self.pending[0] >= self.p['stand_window_s']:
                self._settle()
        if state == 'seated':
            self.armed = True
        elif self.armed and self.post.full_stand(j) and self.pending is None:
            self.armed = False
            # Look back to the start of the rise for frames already at the top
            self.pending = [t, list(self.rise), min([y for _, y in self.rise] + ([h[1]] if h is not None else []))]
            if h is not None:
                self.pending[1].append((t, h[1]))
        # The rise since the person was last seated (for the look-back)
        if state == 'seated':
            self.rise = []
        elif h is not None:
            self.rise.append((t, h[1]))
        # The arms: crossed on the chest, the wrists stay well above the hips
        h = pair(j, 'Hip')
        low = False
        if h is not None and state != 'seated':
            for w in (pt(j, 'lWrist'), pt(j, 'rWrist')):
                if w is not None and w[1] >= h[1] + self.p['hands_low_torso'] * self.ref:
                    low = True
        if low:
            if self.low_since is None:
                self.low_since = t
            if t - self.low_since >= self.p['hands_low_s'] and self.arms_used_at is None:
                self.arms_used_at = t
        else:
            self.low_since = None


# MARK: - TUG

class TUG:
    """Seated at the chair (from Ready) → up → away → seated again. The end is when the hips came to rest on the
    seat (STEADI: sits down): once seated, the first frame within stand_top_torso of the hips' lowest point over the
    next stand_window_s (or until they rise again)."""

    def __init__(self, ref: float, chair_hips, params=None):
        self.p = params or LIVE_PARAMS
        self.ref = ref
        self.chair = chair_hips
        self.post = Posture(ref, self.p)
        self.post.state = 'seated'
        self.rose_at = None
        self.away_at = None
        self.sitting = None             # [time seated, [(t, hip y)…], lowest hip y (largest y)]
        self.end_at = None

    def update(self, t: float, j):
        if self.end_at is not None:
            return
        state = self.post.update(j)
        h = pair(j, 'Hip')
        if self.rose_at is None and state == 'standing':
            self.rose_at = t
        if self.rose_at is not None and self.away_at is None and h is not None \
                and abs(h[0] - self.chair[0]) > self.p['tug_away_torso'] * self.ref:
            self.away_at = t
        if self.sitting is not None:
            if state != 'seated':
                self.sitting = None
            else:
                if h is not None:
                    self.sitting[1].append((t, h[1]))
                    self.sitting[2] = max(self.sitting[2], h[1])
                if t - self.sitting[0] >= self.p['stand_window_s']:
                    self.end_at = self.sitting[0]
                    for tt, y in self.sitting[1]:
                        if y >= self.sitting[2] - self.p['stand_top_torso'] * self.ref:
                            self.end_at = tt
                            break
        elif self.away_at is not None and state == 'seated' and h is not None:
            self.sitting = [t, [(t, h[1])], h[1]]


# MARK: - walk

class LineCross:
    """The first foot passing the end line (its heel past it, as synth.walk and measures.walk time it), calibrated
    by standing with the heels on that line: an ankle then is where a walking ankle is when its heel reaches the
    line."""

    def __init__(self, start_x: float, end_x: float, params=None):
        self.p = params or LIVE_PARAMS
        self.end_x = end_x
        self.dir = 1.0 if end_x >= start_x else -1.0
        self.run = 0
        self.first = None
        self.cross_at = None

    def update(self, t: float, j):
        if self.cross_at is not None:
            return
        past = False
        for a in (pt(j, 'lAnkle'), pt(j, 'rAnkle')):
            if a is not None and (a[0] - self.end_x) * self.dir >= 0:
                past = True
        if past:
            if self.run == 0:
                self.first = t
            self.run += 1
            if self.run >= self.p['cross_frames']:
                self.cross_at = self.first
        else:
            self.run = 0


def stand_place(frames) -> float:
    """Calibration: the median ankle x while standing still on a line (toes touching the start line; heels on the
    end line)."""
    xs = []
    for _, j in frames:
        a = pair(j, 'Ankle')
        if a is not None:
            xs.append(a[0])
    return median(xs)


# MARK: - balance

class Stance:
    """A balance position from its start: a step (an ankle moving step_torso) or sitting down ends it."""

    def __init__(self, ref: float, start: float, params=None):
        self.p = params or LIVE_PARAMS
        self.ref = ref
        self.start = start
        self.base = {}                  # ankle → [sum x, sum y, n] over the settle time
        self.run = 0
        self.first = None
        self.lost_at = None
        self.post = Posture(ref, self.p)
        self.post.state = 'standing'

    def update(self, t: float, j):
        if self.lost_at is not None or t < self.start:
            return
        if self.post.update(j) == 'seated':
            self.lost_at = t
            return
        settle = t < self.start + self.p['balance_settle_s']
        moved = False
        for name in ('lAnkle', 'rAnkle'):
            a = pt(j, name)
            if a is None:
                continue
            if settle:
                s = self.base.setdefault(name, [0.0, 0.0, 0])
                s[0] += a[0]
                s[1] += a[1]
                s[2] += 1
            elif name in self.base:
                s = self.base[name]
                if dist(a, (s[0] / s[2], s[1] / s[2])) > self.p['step_torso'] * self.ref:
                    moved = True
        if moved:
            if self.run == 0:
                self.first = t
            self.run += 1
            if self.run >= self.p['step_frames']:
                self.lost_at = self.first
        else:
            self.run = 0


# MARK: - step in place

class KneeLifts:
    """2 min step: right-knee lifts reaching the Senior Fitness Test's target, midway between the kneecap and the
    hip crest, i.e. half the thigh's height (measures.py's 0.55 with its margin), from the standing Ready."""

    def __init__(self, ready_frames, side: str = 'right', params=None):
        self.p = params or LIVE_PARAMS
        k = side[0]
        self.knee, self.hip = k + 'Knee', k + 'Hip'
        ky = [pt(j, self.knee)[1] for _, j in ready_frames if pt(j, self.knee) is not None]
        hy = [pt(j, self.hip)[1] for _, j in ready_frames if pt(j, self.hip) is not None]
        self.knee_y, self.hip_y = median(ky), median(hy)
        self.armed = True
        self.times = []

    def update(self, t: float, j):
        k = pt(j, self.knee)
        thigh = self.knee_y - self.hip_y
        if k is None or not (thigh > 0):
            return
        rise = (self.knee_y - k[1]) / thigh
        if self.armed and rise >= self.p['knee_target']:
            self.armed = False
            self.times.append(t)
        elif not self.armed and rise <= self.p['knee_reset']:
            self.armed = True


# MARK: - arm curl

class Curls:
    """30 s arm curl: the wrist coming up to the shoulder (curl_top of the hanging arm's length), counted once until
    the arm is down again (curl_bottom)."""

    def __init__(self, ready_frames, side: str = 'right', params=None):
        self.p = params or LIVE_PARAMS
        k = side[0]
        self.sh, self.el, self.wr = k + 'Shoulder', k + 'Elbow', k + 'Wrist'
        lengths = []
        for _, j in ready_frames:
            s, e, w = pt(j, self.sh), pt(j, self.el), pt(j, self.wr)
            if s is not None and e is not None and w is not None:
                lengths.append(dist(s, e) + dist(e, w))
        self.arm = median(lengths)
        self.armed = True
        self.times = []

    def update(self, t: float, j):
        s, w = pt(j, self.sh), pt(j, self.wr)
        if s is None or w is None or not (self.arm > 0):
            return
        d = dist(s, w) / self.arm
        if self.armed and d <= self.p['curl_top']:
            self.armed = False
            self.times.append(t)
        elif not self.armed and d >= self.p['curl_bottom']:
            self.armed = True


# MARK: - falls

class Fall:
    """Someone may have fallen: for fall_s, the hips near the floor (within fall_hip_ratio torsos of the ankles'
    height), or the trunk lying (past fall_lean_deg) with the hips low, or the body lying along the line of sight
    (shoulders and hips both low); or the person gone for fall_lost_s right after the hips dropped fast."""

    def __init__(self, ref: float, params=None):
        self.p = params or LIVE_PARAMS
        self.ref = ref
        self.since = None
        self.alarm_at = None
        self.last = None                # (t, hip y)
        self.drop_speed = 0.0
        self.lost_since = None

    def update(self, t: float, j):
        if self.alarm_at is not None:
            return
        h, a = pair(j, 'Hip'), pair(j, 'Ankle')
        if h is None:
            if self.lost_since is None:
                self.lost_since = t
            if self.drop_speed >= self.p['fall_drop_speed'] and t - self.lost_since >= self.p['fall_lost_s']:
                self.alarm_at = t
            return
        self.lost_since = None
        if self.last is not None and t > self.last[0]:
            v = (h[1] - self.last[1]) / (t - self.last[0]) / self.ref
            self.drop_speed = max(v, self.drop_speed * 0.5)
        self.last = (t, h[1])
        low = False
        if a is not None:
            gap = (a[1] - h[1]) / self.ref
            lean = lean_deg(j)
            sh = pair(j, 'Shoulder')
            # Lying along the line of sight looks short rather than flat: the shoulders end up little higher than
            # the hips (seated, even leaning far forward, the hips stay a torso above the ankles)
            flat = sh is not None and (a[1] - sh[1]) / self.ref < self.p['fall_flat_shoulder_ratio']
            low = gap < self.p['fall_hip_ratio'] or \
                (lean == lean and lean > self.p['fall_lean_deg'] and gap < self.p['fall_lean_hip_ratio']) or \
                (flat and gap < self.p['fall_flat_hip_ratio'])
        if low:
            if self.since is None:
                self.since = t
            if t - self.since >= self.p['fall_s']:
                self.alarm_at = t
        else:
            self.since = None


# MARK: - from the synthetic movers

def project(series3d, width: int = 1280, height: int = 720, hfov_deg: float = 69.0, fps: float = 15.0,
            seed: int = 0, pixel_noise: float = 1.5):
    """synth 3D camera-frame output → live 2D COCO frames at about `fps` (every n-th frame), as YOLO26n would give:
    a pinhole camera with the main lens's field of view; eyes and ears unseen."""
    import random
    from .series import IDX
    rng = random.Random(seed)
    focal = width / 2 / math.tan(math.radians(hfov_deg) / 2)
    step = max(1, int(round(1.0 / fps / max(series3d.times[1] - series3d.times[0], 1e-6))))
    names = {'nose': 'nose', 'lShoulder': 'lShoulder', 'rShoulder': 'rShoulder', 'lElbow': 'lElbow',
             'rElbow': 'rElbow', 'lWrist': 'lWrist', 'rWrist': 'rWrist', 'lHip': 'lHip', 'rHip': 'rHip',
             'lKnee': 'lKnee', 'rKnee': 'rKnee', 'lAnkle': 'lAnkle', 'rAnkle': 'rAnkle'}
    out = []
    for i in range(0, len(series3d.times), step):
        row = series3d.xyz[i]
        j = [(NAN, NAN)] * 17
        for coco, syn in names.items():
            X, Y, Z = row[IDX[syn]]
            if not (Z == Z) or Z <= 0.1:
                continue
            u = focal * X / Z + width / 2 + rng.gauss(0, pixel_noise)
            v = focal * Y / Z + height / 2 + rng.gauss(0, pixel_noise)
            j[CI[coco]] = (u / height, v / height)
        out.append((series3d.times[i], j))
    return out


# MARK: - replay (the parity fixtures run each detector the way the app does)

def replay(call: dict, frames, calib=None) -> dict:
    """Runs Ready on the frames up to call['ready_until'] (in call['posture']), then the detector on the frames from
    call['start'] to call['end']. Knee lifts and curls take their reference from the frames before ready_until; the
    walk's end line from `calib` (standing with the heels on it) and its start line from those first frames."""
    det = call['detector']
    until = call.get('ready_until', 1e9)
    r = Ready(call.get('posture'))
    for t, j in frames:
        if t > until:
            break
        if r.update(t, j):
            break
    out = {'ready_at': r.ready_at, 'ref': r.ref, 'hips': list(r.hips) if r.hips is not None else None}
    start, end = call.get('start', -1e9), call.get('end', 1e9)
    run = [(t, j) for t, j in frames if start <= t <= end]
    before = [(t, j) for t, j in frames if t < until]
    if det == 'stands':
        d = Stands(r.ref, call.get('target'))
        for t, j in run:
            d.update(t, j)
        out.update({'times': d.times, 'done_at': d.done_at, 'arms_used_at': d.arms_used_at})
    elif det == 'tug':
        d = TUG(r.ref, r.hips)
        for t, j in run:
            d.update(t, j)
        out.update({'rose_at': d.rose_at, 'away_at': d.away_at, 'end_at': d.end_at})
    elif det == 'walk':
        sx, ex = stand_place(before), stand_place(calib or [])
        d = LineCross(sx, ex)
        for t, j in run:
            d.update(t, j)
        out.update({'start_x': sx, 'end_x': ex, 'cross_at': d.cross_at})
    elif det == 'stance':
        lost = []
        for w in call['windows']:
            d = Stance(r.ref, w)
            for t, j in frames:
                if w <= t <= w + call.get('length', 10.0):
                    d.update(t, j)
            lost.append(d.lost_at)
        out['lost'] = lost
    elif det == 'knees':
        d = KneeLifts(before, call.get('side', 'right'))
        for t, j in run:
            d.update(t, j)
        out['times'] = d.times
    elif det == 'curls':
        d = Curls(before, call.get('side', 'right'))
        for t, j in run:
            d.update(t, j)
        out['times'] = d.times
    elif det == 'fall':
        d = Fall(r.ref)
        for t, j in run:
            d.update(t, j)
        out['alarm_at'] = d.alarm_at
    return out
