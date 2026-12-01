# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""A body keypoint time series for the video estimates, and the small numerical helpers they share.

Mirrors MoveWell/Assessment/BodySeries.swift. Every helper is written out (no library smoothing, no FFT,
no numpy percentile) so the Swift port can match it number for number.

Coordinates
  3D (InstantHMR): metres, camera frame (x right, y down, z forward). `metric` is True.
  2D (YOLO fallback): x × aspect and y, both in units of the frame height, z = 0. `metric` is False.
Missing keypoints are NaN. No gravity is used: "up" is estimated from the body itself (series.estimate_up), so the
phone's tilt does not matter for 3D tracks.
"""
from __future__ import annotations
import math
from dataclasses import dataclass, field

JOINTS = ['nose', 'neck', 'lShoulder', 'rShoulder', 'lElbow', 'rElbow', 'lWrist', 'rWrist',
          'lHip', 'rHip', 'lKnee', 'rKnee', 'lAnkle', 'rAnkle', 'lHeel', 'rHeel', 'lToe', 'rToe',
          'lFinger', 'rFinger',     # middle fingertips (InstantHMR only; YOLO has no hand points)
          'lIndexTip', 'rIndexTip', 'lIndexBase', 'rIndexBase', 'lPinkyBase', 'rPinkyBase']
#   The last six (InstantHMR only): index fingertips (finger-to-nose) and the knuckles at the base of the index and
#   little fingers (the turn of the palm in the arm-drift hold). Older recordings and fixtures without them read
#   them as missing.
IDX = {n: i for i, n in enumerate(JOINTS)}
J = len(JOINTS)

NAN = float('nan')
Vec = tuple  # (x, y, z)


@dataclass
class Series:
    times: list[float]
    xyz: list[list[Vec]]            # T × J × 3
    is3d: bool = True
    metric: bool = True
    source: str = 'synthetic'

    @property
    def count(self) -> int:
        return len(self.times)

    def p(self, t: int, name: str) -> Vec:
        return self.xyz[t][IDX[name]]

    def fps(self) -> float:
        steps = [b - a for a, b in zip(self.times, self.times[1:]) if b > a]
        dt = median(steps)
        return 1.0 / dt if dt == dt and dt > 0 else NAN


# ---------------------------------------------------------------- vectors

def finite(v: Vec) -> bool:
    return all(math.isfinite(c) for c in v)


def add(a: Vec, b: Vec) -> Vec:
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def sub(a: Vec, b: Vec) -> Vec:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def mul(a: Vec, k: float) -> Vec:
    return (a[0] * k, a[1] * k, a[2] * k)


def dot(a: Vec, b: Vec) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def cross(a: Vec, b: Vec) -> Vec:
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def norm(a: Vec) -> float:
    return math.sqrt(dot(a, a))


def unit(a: Vec) -> Vec:
    n = norm(a)
    return (NAN, NAN, NAN) if not (n > 1e-12) else mul(a, 1.0 / n)


def mid(a: Vec, b: Vec) -> Vec:
    return mul(add(a, b), 0.5)


def angle_deg(a: Vec, b: Vec) -> float:
    """Angle between two vectors, degrees (NaN if either is degenerate)."""
    na, nb = norm(a), norm(b)
    if not (na > 1e-12 and nb > 1e-12):
        return NAN
    c = max(-1.0, min(1.0, dot(a, b) / (na * nb)))
    return math.degrees(math.acos(c))


# ---------------------------------------------------------------- statistics

def percentile(values, q: float) -> float:
    """Linear interpolation between closest ranks (numpy 'linear', R type 7) over the finite values."""
    v = sorted(x for x in values if x == x and math.isfinite(x))
    if not v:
        return NAN
    if len(v) == 1:
        return v[0]
    pos = (len(v) - 1) * q / 100.0
    lo = int(math.floor(pos))
    hi = min(lo + 1, len(v) - 1)
    return v[lo] + (v[hi] - v[lo]) * (pos - lo)


def median(values) -> float:
    return percentile(values, 50.0)


def mean(values) -> float:
    v = [x for x in values if x == x and math.isfinite(x)]
    return sum(v) / len(v) if v else NAN


def std(values) -> float:
    """Population standard deviation of the finite values."""
    v = [x for x in values if x == x and math.isfinite(x)]
    if len(v) < 2:
        return NAN
    m = sum(v) / len(v)
    return math.sqrt(sum((x - m) ** 2 for x in v) / len(v))


def odd_window(seconds: float, fps: float) -> int:
    n = max(1, int(round(seconds * fps)))
    return n if n % 2 == 1 else n + 1


def smooth(x: list[float], win: int) -> list[float]:
    """Centred moving average over the finite values in the window (NaN where none are)."""
    h = win // 2
    out = []
    for i in range(len(x)):
        s, n = 0.0, 0
        for j in range(max(0, i - h), min(len(x), i + h + 1)):
            if x[j] == x[j]:
                s += x[j]
                n += 1
        out.append(s / n if n else NAN)
    return out


def fill_gaps(x: list[float], times: list[float], max_gap: float) -> list[float]:
    """Linear interpolation across runs of NaN no longer than max_gap seconds (between finite neighbours)."""
    out = list(x)
    n = len(x)
    i = 0
    while i < n:
        if out[i] == out[i]:
            i += 1
            continue
        j = i
        while j < n and not (out[j] == out[j]):
            j += 1
        if i > 0 and j < n and times[j] - times[i - 1] <= max_gap:
            a, b = out[i - 1], out[j]
            t0, t1 = times[i - 1], times[j]
            for k in range(i, j):
                out[k] = a + (b - a) * (times[k] - t0) / (t1 - t0)
        i = j
    return out


def crossing_time(times, x, i: int, level: float) -> float:
    """Time between frames i-1 and i where x crosses level (linear)."""
    a, b = x[i - 1], x[i]
    if not (a == a and b == b) or a == b:
        return times[i]
    f = (level - a) / (b - a)
    f = max(0.0, min(1.0, f))
    return times[i - 1] + f * (times[i] - times[i - 1])


def value_at(times, x, t: float) -> float:
    """Linear interpolation of x at time t (NaN outside or across a NaN)."""
    if not times or t < times[0] or t > times[-1]:
        return NAN
    for i in range(1, len(times)):
        if times[i] >= t:
            a, b = x[i - 1], x[i]
            if not (a == a and b == b):
                return NAN
            if times[i] == times[i - 1]:
                return b
            return a + (b - a) * (t - times[i - 1]) / (times[i] - times[i - 1])
    return x[-1]


def local_maxima(x: list[float], times: list[float], min_separation: float, min_prominence: float) -> list[int]:
    """Indices of local maxima at least min_separation s apart (taller first) whose prominence — height above the
    higher of the two minima between it and the nearest taller peak (or the series end) on each side — is at least
    min_prominence."""
    n = len(x)
    cand = [i for i in range(1, n - 1) if x[i] == x[i] and x[i - 1] == x[i - 1] and x[i + 1] == x[i + 1]
            and x[i] > x[i - 1] and x[i] >= x[i + 1]]
    keep = []
    for i in cand:
        left_min = x[i]
        j = i - 1
        while j >= 0 and not (x[j] == x[j] and x[j] > x[i]):
            if x[j] == x[j]:
                left_min = min(left_min, x[j])
            j -= 1
        right_min = x[i]
        j = i + 1
        while j < n and not (x[j] == x[j] and x[j] > x[i]):
            if x[j] == x[j]:
                right_min = min(right_min, x[j])
            j += 1
        if x[i] - max(left_min, right_min) >= min_prominence:
            keep.append(i)
    keep.sort(key=lambda i: (-x[i], i))
    chosen: list[int] = []
    for i in keep:
        if all(abs(times[i] - times[k]) >= min_separation for k in chosen):
            chosen.append(i)
    return sorted(chosen)


# ---------------------------------------------------------------- body signals

def joint_series(s: Series, name: str, max_gap: float = 0.5) -> list[Vec]:
    """One joint over time with short gaps filled (per coordinate)."""
    j = IDX[name]
    cols = [[s.xyz[t][j][c] if j < len(s.xyz[t]) else NAN for t in range(s.count)] for c in range(3)]
    if s.is3d:
        cols = [fill_gaps(col, s.times, max_gap) for col in cols]
    else:
        # 2D: z is 0 wherever x and y are known (after filling).
        cols = [fill_gaps(col, s.times, max_gap) for col in cols[:2]]
        cols.append([0.0 if cols[0][t] == cols[0][t] and cols[1][t] == cols[1][t] else NAN for t in range(s.count)])
    return [(cols[0][t], cols[1][t], cols[2][t]) for t in range(s.count)]


def mids(a: list[Vec], b: list[Vec]) -> list[Vec]:
    return [mid(p, q) if finite(p) and finite(q) else (p if finite(p) else q) for p, q in zip(a, b)]


@dataclass
class Body:
    """Gap-filled joints and the derived body signals the measures share."""
    s: Series
    j: dict = field(default_factory=dict)
    hip: list = field(default_factory=list)       # hip midpoint
    ankle: list = field(default_factory=list)     # ankle midpoint
    neck: list = field(default_factory=list)
    leg_length: float = NAN                       # median thigh + shank (units of the series)
    knee_angle: list = field(default_factory=list)
    up: Vec = (0.0, -1.0, 0.0)
    e1: Vec = (1.0, 0.0, 0.0)                     # horizontal axes (perpendicular to up)
    e2: Vec = (0.0, 0.0, 1.0)
    height_ratio: list = field(default_factory=list)  # (hip − ankle)·up / leg length
    fps: float = NAN


def knee_angle(hip: Vec, knee: Vec, ankle: Vec) -> float:
    if not (finite(hip) and finite(knee) and finite(ankle)):
        return NAN
    return angle_deg(sub(hip, knee), sub(ankle, knee))


def build_body(s: Series) -> Body:
    b = Body(s=s)
    b.fps = s.fps()
    for name in JOINTS:
        b.j[name] = joint_series(s, name)
    b.hip = mids(b.j['lHip'], b.j['rHip'])
    b.ankle = mids(b.j['lAnkle'], b.j['rAnkle'])
    neck = []
    for t in range(s.count):
        n = b.j['neck'][t]
        if not finite(n):
            ls, rs = b.j['lShoulder'][t], b.j['rShoulder'][t]
            n = mid(ls, rs) if finite(ls) and finite(rs) else (NAN, NAN, NAN)
        neck.append(n)
    b.neck = neck
    legs = []
    for t in range(s.count):
        per = []
        for side in 'lr':
            h, k, a = b.j[side + 'Hip'][t], b.j[side + 'Knee'][t], b.j[side + 'Ankle'][t]
            if finite(h) and finite(k) and finite(a):
                per.append(norm(sub(h, k)) + norm(sub(k, a)))
        if per:
            legs.append(sum(per) / len(per))
    b.leg_length = percentile(legs, 75.0) if legs else NAN     # upper quartile: foreshortened frames read short
    ka = []
    for t in range(s.count):
        vals = [knee_angle(b.j[side + 'Hip'][t], b.j[side + 'Knee'][t], b.j[side + 'Ankle'][t]) for side in 'lr']
        ka.append(mean(vals))
    b.knee_angle = ka
    reorient(b, estimate_up(b))
    return b


def reorient(b: Body, up: Vec) -> None:
    """Set up, the horizontal axes and the hip height ratio for that up (a measure may estimate a better up for its
    own movement, e.g. the step test from standing still before the first lift)."""
    b.up = up
    b.e1, b.e2 = horizontal_axes(up)
    hr = []
    for t in range(b.s.count):
        if finite(b.hip[t]) and finite(b.ankle[t]) and b.leg_length > 0:
            hr.append(dot(sub(b.hip[t], b.ankle[t]), b.up) / b.leg_length)
        else:
            hr.append(NAN)
    b.height_ratio = hr


def estimate_up(b: Body) -> Vec:
    """3D: the mean direction ankles → hips over frames with straight knees (>= 160°), else hips → neck.
    2D: image up (the phone is upright on a stand)."""
    if not b.s.is3d:
        return (0.0, -1.0, 0.0)
    acc = (0.0, 0.0, 0.0)
    n = 0
    for t in range(b.s.count):
        if b.knee_angle[t] == b.knee_angle[t] and b.knee_angle[t] >= 160 and finite(b.hip[t]) and finite(b.ankle[t]):
            u = unit(sub(b.hip[t], b.ankle[t]))
            if finite(u):
                acc = add(acc, u)
                n += 1
    if n < 5:
        acc, n = (0.0, 0.0, 0.0), 0
        for t in range(b.s.count):
            if finite(b.hip[t]) and finite(b.neck[t]):
                u = unit(sub(b.neck[t], b.hip[t]))
                if finite(u):
                    acc = add(acc, u)
                    n += 1
    u = unit(acc) if n else (NAN, NAN, NAN)
    return u if finite(u) else (0.0, -1.0, 0.0)


def horizontal_axes(up: Vec) -> tuple[Vec, Vec]:
    """Two unit vectors spanning the plane perpendicular to up: e1 from the camera's x axis, e2 = up × e1."""
    x = (1.0, 0.0, 0.0)
    e1 = unit(sub(x, mul(up, dot(x, up))))
    if not finite(e1):
        z = (0.0, 0.0, 1.0)
        e1 = unit(sub(z, mul(up, dot(z, up))))
    e2 = unit(cross(up, e1))
    return e1, e2


def horizontal(b: Body, v: Vec) -> tuple[float, float]:
    return (dot(v, b.e1), dot(v, b.e2))


def unwrap_deg(a: list[float]) -> list[float]:
    out = []
    prev = None
    offset = 0.0
    for x in a:
        if not (x == x):
            out.append(NAN)
            continue
        if prev is not None:
            d = x + offset - prev
            while d > 180:
                offset -= 360
                d -= 360
            while d < -180:
                offset += 360
                d += 360
        out.append(x + offset)
        prev = x + offset
    return out
